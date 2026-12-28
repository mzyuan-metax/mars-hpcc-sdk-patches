#!/usr/bin/env bash
# run_torch_contention.sh — torch 级计算活动争用格（M22/M23 轴）
#
# 背景：矩阵 C 级 21 格全 CLEAN（最小 holder / 50GB 预留 / 忙碌 DMA 均不阻塞）；
# 本脚本补「对端计算内核活动」轴：torch-holder（持续 matmul）在位时，
#   M22: C 客户端（churn --op exit）退出期是否出现 type:21 重试/挂起；
#   M23: torch 客户端（run_torch_cell 足迹）自然退出是否复现（最贴近 vllm 客户端）。
#
# 用法：bash run_torch_contention.sh [venv-python] [device]
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VENV_PY=${1:?usage: run_torch_contention.sh <venv-python> [device]}
DEV=${2:-0}
TS=$(date -u +%Y%m%d-%H%M%S)
EVID="$HERE/evidence/torch-contention-$TS"
mkdir -p "$EVID"
HOLDER_HOLD=600

log(){ echo "[torch-contention $(date -u '+%T')] $*"; }

start_torch_holder(){ # $1=alloc_mb → TORCH_HOLDER_PID/TORCH_HOLDER_LOG
    local alloc="$1"
    TORCH_HOLDER_LOG="$EVID/torch-holder-alloc${alloc}MB.log"
    setsid "$VENV_PY" "$HERE/src/torch-holder.py" "$HOLDER_HOLD" "$alloc" "$DEV" \
        > "$TORCH_HOLDER_LOG" 2>&1 &
    TORCH_HOLDER_PID=$!
    local i
    for i in $(seq 1 120); do
        grep -q "torch-holder pid=.* ready" "$TORCH_HOLDER_LOG" 2>/dev/null && return 0
        kill -0 "$TORCH_HOLDER_PID" 2>/dev/null || { log "holder died:"; tail -5 "$TORCH_HOLDER_LOG"; return 1; }
        grep -q "type:21" "$TORCH_HOLDER_LOG" 2>/dev/null && { log "holder itself hit type:21 (external contention?)"; return 1; }
        sleep 1
    done
    log "holder not ready in 120s"; return 1
}

stop_torch_holder(){
    [ -z "${TORCH_HOLDER_PID:-}" ] && return 0
    kill -TERM "$TORCH_HOLDER_PID" 2>/dev/null
    local i
    for i in $(seq 1 15); do kill -0 "$TORCH_HOLDER_PID" 2>/dev/null || break; sleep 1; done
    kill -KILL "$TORCH_HOLDER_PID" 2>/dev/null
    wait "$TORCH_HOLDER_PID" 2>/dev/null
    TORCH_HOLDER_PID=""
}

run_observed(){ # $1=name $2=timeout_s $3..=cmd
    local name="$1" tmo="$2"; shift 2
    local out="$EVID/$name.log"
    setsid "$@" > "$out" 2>&1 &
    local pid=$! rc=""
    local t0=$(date +%s)
    while kill -0 "$pid" 2>/dev/null; do
        local now=$(date +%s)
        if [ $((now-t0)) -ge "$tmo" ]; then
            log "$name pid=$pid alive at ${tmo}s — HANG, evidence:"
            bash "$HERE/scripts/collect_hang_evidence.sh" "$pid" "$EVID/hang-evidence-$name.txt" >> "$out" 2>&1
            kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null
            sleep 8; kill -KILL -- "-$pid" 2>/dev/null || kill -KILL "$pid" 2>/dev/null
            rc=124; break
        fi
        sleep 1
    done
    wait "$pid" 2>/dev/null; rc=$?
    [ "$rc" -gt 128 ] && rc=124
    local t21 retry
    t21=$(grep -c "type:21" "$out" 2>/dev/null || true)
    retry=$(grep -c "Retrying" "$out" 2>/dev/null || true)
    log "$name → rc=$rc type21=${t21:-0} retry=${retry:-0} (log $out)"
}

log "GPU precheck:"
ht-smi 2>/dev/null | sed -n '/Process:/,/End of Log/p' | head -8

# ---- M22: torch 计算活动 holder + C 客户端 exit ----
log "== M22: torch-holder(256MB, compute busy) + churn --op exit =="
if start_torch_holder 256; then
    sleep 3
    run_observed M22-churn-exit 240 "$HERE/bin/churn" --op exit --device "$DEV" --tag M22 --work-mb 64
    stop_torch_holder
else
    log "M22 skipped (holder unavailable)"
fi

# ---- M23: torch 计算活动 holder + torch 客户端自然退出 ----
log "== M23: torch-holder(256MB, compute busy) + torch client natural exit =="
if start_torch_holder 256; then
    sleep 3
    # torch 客户端：import + init + 小矩阵乘 + sync → 自然退出（teardown 观测）
    PYCODE='
import os, time
t0=time.time()
import torch
torch.cuda.set_device(int(os.environ.get("PROBE_DEV","0")))
x = torch.randn(1024,1024, device="cuda"); y = x @ x
torch.cuda.synchronize()
print("torch-client workload done %.1fs" % (time.time()-t0), flush=True)
print("returning from main — natural teardown begins", flush=True)
'
    PROBE_DEV=$DEV run_observed M23-torch-client-exit 300 "$VENV_PY" -c "$PYCODE"
    stop_torch_holder
else
    log "M23 skipped (holder unavailable)"
fi

log "torch-contention done. evidence: $EVID"
