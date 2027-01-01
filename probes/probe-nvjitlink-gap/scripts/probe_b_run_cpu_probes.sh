#!/bin/bash
# probe_b_run_cpu_probes.sh — 探针 B CPU 侧探针运行器（不占 GPU、不建上下文）
#
# 顺序：semantics_probe（复核 1–4）→ ltoir_gate_test（B-4）→ wnvrtc_dlto_probe（B-6）
#       → magic_probe（容器取证）
# 前置：先跑 probe_b_build.sh（产物在 work/）。
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROBE_DIR="$(dirname "$HERE")"
OUT="${PROBE_WORK:-$PROBE_DIR/work}"
EV="$PROBE_DIR/evidence"
mkdir -p "$EV"
TS=$(date -u +%Y%m%d-%H%M%S)

echo "== CPU 侧探针（$TS）——GPU 空闲检查无关（全程 CPU）=="
echo "--- [1/4] semantics_probe ---" | tee "$EV/cpu_probes-$TS.log"
taskset -c 0-3 nice -n 10 timeout 300 "$OUT/semantics_probe" 2>&1 | tee -a "$EV/cpu_probes-$TS.log"
echo "rc=$?" | tee -a "$EV/cpu_probes-$TS.log"

echo "--- [2/4] ltoir_gate_test ---" | tee -a "$EV/cpu_probes-$TS.log"
taskset -c 0-3 nice -n 10 timeout 120 "$OUT/ltoir_gate_test" 2>&1 | tee -a "$EV/cpu_probes-$TS.log"
echo "rc=$?" | tee -a "$EV/cpu_probes-$TS.log"

echo "--- [3/4] wnvrtc_dlto_probe ---" | tee -a "$EV/cpu_probes-$TS.log"
taskset -c 0-3 nice -n 10 timeout 300 "$OUT/wnvrtc_dlto_probe" 2>&1 | tee -a "$EV/cpu_probes-$TS.log"
echo "rc=$?" | tee -a "$EV/cpu_probes-$TS.log"

echo "--- [4/4] magic_probe（bitcode 容器格式取证）---" | tee -a "$EV/cpu_probes-$TS.log"
taskset -c 0-3 nice -n 10 timeout 300 "$OUT/magic_probe" 2>&1 | tee -a "$EV/cpu_probes-$TS.log"
echo "rc=$?" | tee -a "$EV/cpu_probes-$TS.log"

echo "== done: $EV/cpu_probes-$TS.log =="
