#!/usr/bin/env bash
# run_torch_cell.sh — torch 级升级格（最贴近 vllm bench 客户端的运行时足迹）
#
# C 探针若不触发 type:21（本仓元发现惯例：缺口上下文依赖），用 torch 级
# 足迹升级：import torch + CUDA 初始化 + 小矩阵乘 + sync → 自然退出
# （teardown 挂起观测点）。需要带 mars torch 的 venv（如 fa-venv）。
#
# 用法：bash run_torch_cell.sh <venv-python> [device] [tag]
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VENV_PY=${1:?usage: run_torch_cell.sh <venv-python> [device] [tag]}
DEV=${2:-0}
TAG=${3:-torch-exit}
TS=$(date -u +%Y%m%d-%H%M%S)
OUT="$HERE/evidence/$TAG-$TS.log"
mkdir -p "$HERE/evidence"

PYCODE='
import os, sys, time
t0 = time.time()
import torch
print("torch", torch.__version__, "import %.1fs" % (time.time()-t0), flush=True)
t1 = time.time()
torch.cuda.set_device(int(os.environ.get("PROBE_DEV", "0")))
x = torch.randn(2048, 2048, device="cuda")
y = x @ x
torch.cuda.synchronize()
print("workload done %.1fs" % (time.time()-t1), flush=True)
print("returning from main — natural teardown begins", flush=True)
'
echo "== torch cell $TAG dev=$DEV venv=$VENV_PY ==" | tee "$OUT"
PROBE_DEV=$DEV setsid "$VENV_PY" -c "$PYCODE" >> "$OUT" 2>&1 &
PID=$!
TMO=300
t0=$(date +%s)
rc=""
while kill -0 "$PID" 2>/dev/null; do
    now=$(date +%s)
    if [ $((now-t0)) -ge "$TMO" ]; then
        echo "[torch-cell] pid=$PID alive at ${TMO}s — HANG, collecting evidence" | tee -a "$OUT"
        bash "$HERE/scripts/collect_hang_evidence.sh" "$PID" "$HERE/evidence/hang-evidence-$TAG-$TS.txt" >> "$OUT" 2>&1
        kill -TERM -- "-$PID" 2>/dev/null || kill -TERM "$PID" 2>/dev/null
        sleep 8
        kill -KILL -- "-$PID" 2>/dev/null || kill -KILL "$PID" 2>/dev/null
        rc=124
        break
    fi
    sleep 1
done
wait "$PID" 2>/dev/null; rc2=$?
[ -z "$rc" ] && rc=$rc2
EL=$(($(date +%s)-t0))
T21=$(grep -c "type:21" "$OUT" || true)
echo "== result: rc=$rc elapsed=${EL}s type21=$T21 log=$OUT" | tee -a "$OUT"
