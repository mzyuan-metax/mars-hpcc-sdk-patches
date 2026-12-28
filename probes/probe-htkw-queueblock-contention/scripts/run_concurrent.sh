#!/usr/bin/env bash
# run_concurrent.sh — 模式 A 定界格：并发队列块创建争用
#
# 背景：teardown-vs-server 全格 CLEAN 后，检验另一争用模式——
# N 个进程**同时**做 ctx+alloc+memcpy+自然退出（队列块创建并发窗）。
# 现场先例：serve 启动期与他会话负载同卡争用窗（vllm 案 TRIAGE §2.2(a)）、
# 本探针首轮 holder 在 serve 启动窗内 type:21（run-20261228-083013-dev0）。
#
# 用法：bash run_concurrent.sh [N] [op] [device]
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
N=${1:-8}
OP=${2:-exit}
DEV=${3:-0}
TS=$(date -u +%Y%m%d-%H%M%S)
EVID="$HERE/evidence/concurrent-$TS"
mkdir -p "$EVID"

echo "== concurrent: N=$N op=$OP dev=$DEV ==" | tee "$EVID/summary.log"
ht-smi 2>/dev/null | sed -n '/Process:/,/End of Log/p' | head -8 | tee -a "$EVID/summary.log"

PIDS=()
for i in $(seq 1 "$N"); do
    setsid "$HERE/bin/churn" --op "$OP" --device "$DEV" --tag "conc-$i" --work-mb 64 \
        > "$EVID/prog-$i.log" 2>&1 &
    PIDS+=($!)
done

TMO=300
t0=$(date +%s)
HANG=0
for i in "${!PIDS[@]}"; do
    pid=${PIDS[$i]}
    while kill -0 "$pid" 2>/dev/null; do
        now=$(date +%s)
        if [ $((now-t0)) -ge "$TMO" ]; then
            echo "prog-$((i+1)) pid=$pid HANG at ${TMO}s — evidence" | tee -a "$EVID/summary.log"
            bash "$HERE/scripts/collect_hang_evidence.sh" "$pid" "$EVID/hang-evidence-prog-$((i+1)).txt" >> "$EVID/summary.log" 2>&1
            kill -TERM -- "-$pid" 2>/dev/null; sleep 5; kill -KILL -- "-$pid" 2>/dev/null
            HANG=1
            break
        fi
        sleep 1
    done
    wait "$pid" 2>/dev/null; rc=$?
    [ "$rc" -gt 128 ] && rc=124
    t21=$(grep -c "type:21" "$EVID/prog-$((i+1)).log" 2>/dev/null || true)
    echo "prog-$((i+1)) pid=$pid rc=$rc type21=${t21:-0}" | tee -a "$EVID/summary.log"
done

T21TOT=$(cat "$EVID"/prog-*.log 2>/dev/null | grep -c "type:21" || true)
RETTYTOT=$(cat "$EVID"/prog-*.log 2>/dev/null | grep -c "Retrying" || true)
SUCC=$(cat "$EVID"/prog-*.log 2>/dev/null | grep -c "Retried ioctl create queue block succeed" || true)
echo "== TOTAL: type21=$T21TOT retry=$RETTYTOT succeed=$SUCC hang=$HANG → $EVID/summary.log" | tee -a "$EVID/summary.log"
ht-smi 2>/dev/null | sed -n '/Process:/,/End of Log/p' | head -8 | tee -a "$EVID/summary.log"
