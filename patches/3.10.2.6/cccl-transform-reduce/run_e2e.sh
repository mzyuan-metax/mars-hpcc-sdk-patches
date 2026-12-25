#!/bin/bash
# cuco 手术包——GPU e2e 运行脚本（~/gpu-run.sh 排队；CPU 限核；timeout 防假死）
# 用法（真机）：./run_e2e.sh [s2|s3|s4|s5|all]
# 纪律：GPU 测试前 ht-smi 复核；跑毕 ht-smi 确认 no process found（闭环）。
set -u
cd "$(dirname "$0")"
LIM="taskset -c 0-7 nice -n 10"
GPURUN="$HOME/gpu-run.sh"
mkdir -p logs
TARGET="${1:-all}"
rc=0
for t in s2_cuco_shim_map s3_cuco_shim_set s4_hash_e2e s5_warp64_container s6_traversal; do
  [ "$TARGET" = "all" ] || [ "$TARGET" = "${t%%_*}" ] || continue
  [ -x "bin/$t" ] || { echo "$t SKIP (bin/$t 不存在，先跑 build_e2e.sh)"; continue; }
  echo "=== run $t ==="
  # -g 1：单卡任务（最多 2 并行）；-t 600：s5 规模 1M keys 留足余量；s2/s3/s4 毫秒-秒级
  if [ -x "$GPURUN" ]; then
    $GPURUN -g 1 -t 600 $LIM "./bin/$t" > "logs/${t}_run.log" 2>&1
  else
    timeout -t 600 $LIM "./bin/$t" > "logs/${t}_run.log" 2>&1
  fi
  erc=$?
  tail -25 "logs/${t}_run.log"
  [ $erc -eq 0 ] || { echo "$t RUN-FAIL (exit $erc)"; rc=1; }
done
exit $rc
