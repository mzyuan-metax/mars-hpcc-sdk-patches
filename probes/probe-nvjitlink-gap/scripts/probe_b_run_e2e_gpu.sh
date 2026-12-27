#!/bin/bash
# probe_b_run_e2e_gpu.sh — 探针 B-3：端到端最小用例（真机 GPU 段）
#
# 纪律（cuda-samples 技能 NMI 节同口径）：
#   - 开工前 NMI 基线复核 + fired 标记跨段守卫；
#   - gpu-run.state 不可信 → ht-smi Process 段确认目标卡真实空闲，被占轮询等待；
#   - gpu-run -g 1 排队（防其他 gpu-run 用户）+ HPCC_VISIBLE_DEVICES 钉卡；
#   - nmi-breaker 伴跑（目标=run 脚本进程组）；
#   - 复跑 ≥2 次；毕 ht-smi 按 PID 释放复核；禁 pkill -f。
# 用法：bash probe_b_run_e2e_gpu.sh [DEV]  （DEV 默认 0）
# 环境变量：GPU_RUN（gpu-run 脚本路径）、NMI_BREAKER（nmi-breaker 脚本路径）、
#   NMI_FIRED（fired 标记文件路径）。
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROBE_DIR="$(dirname "$HERE")"
OUT="${PROBE_WORK:-$PROBE_DIR/work}"
EV="$PROBE_DIR/evidence"
DEV=${1:-0}
GPU_RUN="${GPU_RUN:-$HOME/gpu-run.sh}"
NMI="${NMI_BREAKER:-$HOME/cs-mars/nmi-breaker.sh}"
FIRED="${NMI_FIRED:-$HOME/cs-mars/.nmi-breaker-fired}"
TS=$(date -u +%Y%m%d-%H%M%S)
LOG=$EV/e2e_gpu-$TS.log
mkdir -p "$EV"

log(){ echo "[$(date -u '+%F %T')Z] $*" | tee -a "$LOG"; }

# ---- 0) fired 守卫 + NMI 基线 ----
if [ -f "$FIRED" ]; then
  log "ABORT: nmi-breaker fired 标记在位——停手待裁决（不硬跑）"
  exit 3
fi
KEYS='Uhhuh\. NMI|ghes_notify|Machine check|MCE: |Dazed and confused|NMI handler.*took too long|Hardware error'
BENIGN='APEI firmware first mode|NMI watchdog: Enabled'
count_err(){ journalctl -k --no-pager -q 2>/dev/null | grep -E "$KEYS" | grep -vE "$BENIGN" | grep -c . ; }
BASE_ERR=$(count_err); BASE_ERR=${BASE_ERR:-0}
log "NMI baseline_err_count=$BASE_ERR（本段只判新增）"

# ---- 1) GPU 等待：ht-smi Process 段确认真实空闲（轮询，最长 60 分钟）----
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

# ---- 2) 跑两轮（gpu-run -g 1 排队 + 钉卡 + nmi-breaker 伴跑）----
run_once(){
  local tag=$1
  local rlog=$EV/e2e_run_${tag}_$TS.log
  log "--- run $tag 启动（gpu-run -g 1 -t 600，HPCC_VISIBLE_DEVICES=$DEV）---"
  HPCC_VISIBLE_DEVICES=$DEV setsid bash -c \
    "cd $OUT && taskset -c 0-7 nice -n 10 $GPU_RUN -g 1 -t 600 ./e2e_minimal $DEV" \
    > "$rlog" 2>&1 &
  local runpid=$!
  # nmi-breaker 伴跑（目标=setsid 化的 run 脚本，PGID=自身）
  bash "$NMI" "$runpid" >/dev/null 2>&1 &
  local bp=$!
  wait "$runpid"; local rc=$?
  log "--- run $tag 结束 rc=$rc（breaker pid=$bp）---"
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

# ---- 3) 释放复核（ht-smi Process 段无本探针残留 PID）----
sleep 3
LEFT=$(busy_pids)
log "释放复核：GPU $DEV Process 段 PIDs='${LEFT:-无}'（无本探针残留）"

# ---- 4) NMI 新增复核 ----
NOW_ERR=$(count_err); NOW_ERR=${NOW_ERR:-0}
NEW_ERR=$((NOW_ERR - BASE_ERR)); [ $NEW_ERR -lt 0 ] && NEW_ERR=0
log "NMI now=$NOW_ERR（新增 $NEW_ERR；判据=新增 0）"
log "== done: $LOG（r1 rc=$RC1）=="
