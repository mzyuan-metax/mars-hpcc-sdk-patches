#!/usr/bin/env bash
# probe_d_consumer_e2e_gpu.sh — 探针 D-6：消费方级 e2e（安装态消费，GPU 段）
#
# 与探针 B-3 的差异：B-3 消费 work/ 目录构建产物（原型形态）；本段 = **安装态
# 消费**（lib/libnvJitLink.so 从 <prefix>/lib 经 -lnvJitLink 链接、统一声明头
# 内容同源核验在 D-1）——「JIT 链接→加载→执行」全链经安装态 shim 打通。
# 用例 = e2e_minimal（hcrtc 编译 vecadd → 平台 bitcode 容器 → shim 链接面 →
# hcModuleLoadData → 执行 → 数值对拍，65536 元素）。
# 纪律（probe_b_run_e2e_gpu.sh 同口径）：NMI 基线 + fired 守卫；ht-smi Process
#   段确认真实空闲（gpu-run.state 不可信）；gpu-run -g 1 排队 + 钉卡；
#   nmi-breaker 伴跑；复跑 ≥2；毕 ht-smi 按 PID 释放复核；禁 pkill -f。
# 用法：bash probe_d_consumer_e2e_gpu.sh [DEV]  （DEV 默认 0）
# 环境变量：SHIM_INSTALL_PREFIX、PROBE_WORK、HPCC、GPU_RUN、NMI_BREAKER、NMI_FIRED。
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROBE_DIR="$(dirname "$HERE")"
REPO_ROOT="$(dirname "$(dirname "$PROBE_DIR")")"
OUT="${PROBE_WORK:-$PROBE_DIR/work}"
PREFIX="${SHIM_INSTALL_PREFIX:-$OUT/shim-install}"
HPCC="${HPCC:-/opt/hpcc}"
EV="$PROBE_DIR/evidence"
DEV=${1:-0}
GPU_RUN="${GPU_RUN:-$HOME/gpu-run.sh}"
NMI="${NMI_BREAKER:-$HOME/cs-mars/nmi-breaker.sh}"
FIRED="${NMI_FIRED:-$HOME/cs-mars/.nmi-breaker-fired}"
TS=$(date -u +%Y%m%d-%H%M%S)
LOG=$EV/consumer_e2e_gpu-$TS.log
mkdir -p "$EV" "$OUT"

log(){ echo "[$(date -u '+%F %T')Z] $*" | tee -a "$LOG"; }

# ---- 0) 构建（安装态消费面）----
{
log "== 探针 D-6：消费方级 e2e（安装态，$TS）=="
log "--- 构建 e2e_minimal（-L$PREFIX/lib -lnvJitLink 安装态链接）---"
# 注：e2e_minimal.c include "nvJitLink_shim.h"（转发头 → 统一声明面，相对路径
# 解析、内容与 <prefix>/include/nvJitLink.h 同源——D-1 已 diff 核验）；
# 被测库 = 安装态 <prefix>/lib/libnvJitLink.so。
taskset -c 0-3 nice -n 10 gcc -O2 -Wall \
  -I"$PREFIX/include" -I"$REPO_ROOT/patches/nvjitlink-shim/src" \
  -I"$HPCC/include" "$PROBE_DIR/src/e2e_minimal.c" \
  -o "$OUT/e2e_consumer" \
  -L"$PREFIX/lib" -lnvJitLink -L"$HPCC/lib" -lhcruntime -lm \
  -Wl,-rpath,"$PREFIX/lib" -Wl,-rpath,"$HPCC/lib"
RC=$?
log "build rc=$RC（NEEDED 核验：）"
readelf -d "$OUT/e2e_consumer" 2>/dev/null | grep NEEDED | tr '\n' ' ' | tee -a "$LOG"
echo
ldd "$OUT/e2e_consumer" 2>/dev/null | grep -E 'nvJitLink|not found' | tee -a "$LOG"
if [ "$RC" -ne 0 ]; then
  log "RESULT: FAIL（构建失败）"
  exit 1
fi

# ---- 1) fired 守卫 + NMI 基线 ----
if [ -f "$FIRED" ]; then
  log "ABORT: nmi-breaker fired 标记在位——停手待裁决（不硬跑）"
  exit 3
fi
KEYS='Uhhuh\. NMI|ghes_notify|Machine check|MCE: |Dazed and confused|NMI handler.*took too long|Hardware error'
BENIGN='APEI firmware first mode|NMI watchdog: Enabled'
count_err(){ journalctl -k --no-pager -q 2>/dev/null | grep -E "$KEYS" | grep -vE "$BENIGN" | grep -c . ; }
BASE_ERR=$(count_err); BASE_ERR=${BASE_ERR:-0}
log "NMI baseline_err_count=$BASE_ERR（本段只判新增）"

# ---- 2) GPU 等待：ht-smi Process 段确认真实空闲 ----
busy_pids(){
  ht-smi 2>/dev/null | awk -v dev="$DEV" '
    /Process:/{inp=1; next}
    inp && /^\|/ {
      line=$0; gsub(/\|/, " ", line)
      nf=split(line, t, " ")
      gpu=""; pid=""
      for(i=1; i<=nf; i++){
        if(t[i]=="") continue
        if(gpu==""){ gpu=t[i]; continue }
        if(pid==""){ pid=t[i]; break }
      }
      if (gpu==dev && pid ~ /^[0-9]+$/) print pid
    }'
}
FREE=0
for i in $(seq 1 240); do
  PIDS=$(busy_pids)
  if [ -z "$PIDS" ]; then FREE=1; log "GPU $DEV 空闲（第 $i 轮）"; break; fi
  log "GPU $DEV 被占（PIDs: $PIDS）——轮询等待（第 $i/240 轮）"
  sleep 15
done
if [ $FREE -eq 0 ]; then
  log "ABORT: 等待窗口（60 分钟）内 GPU $DEV 未释放——排队状态上报，GPU 段结果随报"
  exit 4
fi

# ---- 3) 跑两轮 ----
run_once(){
  local tag=$1
  local rlog=$EV/consumer_e2e_run_${tag}_$TS.log
  log "--- run $tag 启动（gpu-run -g 1 -t 600，HPCC_VISIBLE_DEVICES=$DEV）---"
  HPCC_VISIBLE_DEVICES=$DEV setsid bash -c \
    "cd $OUT && taskset -c 0-7 nice -n 10 $GPU_RUN -g 1 -t 600 ./e2e_consumer $DEV" \
    > "$rlog" 2>&1 &
  local runpid=$!
  bash "$NMI" "$runpid" >/dev/null 2>&1 &
  wait "$runpid"; local rc=$?
  log "--- run $tag 结束 rc=$rc ---"
  tail -6 "$rlog" | tee -a "$LOG"
  if [ -f "$FIRED" ]; then
    log "ABORT: nmi-breaker fired——停手待裁决"
    exit 3
  fi
  return $rc
}

run_once r1; RC1=$?
if [ $RC1 -ne 0 ]; then
  log "run r1 非零（rc=$RC1）——不盲重试，记录现场"
else
  sleep 5
  run_once r2; RC2=$?
fi

# ---- 4) 释放复核 + NMI 新增复核 ----
sleep 3
LEFT=$(busy_pids)
log "释放复核：GPU $DEV Process 段 PIDs='${LEFT:-无}'（无本探针残留）"
NOW_ERR=$(count_err); NOW_ERR=${NOW_ERR:-0}
NEW_ERR=$((NOW_ERR - BASE_ERR)); [ $NEW_ERR -lt 0 ] && NEW_ERR=0
log "NMI now=$NOW_ERR（新增 $NEW_ERR；判据=新增 0）"
log "== done: $LOG（r1 rc=$RC1）=="
} 2>&1 | tee -a "$LOG"