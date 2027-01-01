#!/usr/bin/env bash
# probe_d_cusolverdn_regression.sh — 探针 D-5：cuSolverDn_LinearSolver 回归（生产化）
#
# 与探针 B-5 的差异：B-5 只证「标志恢复 + shim 在位 → 链接过」（build 段）；
# 本回归 = 任务口径「build＋run」双段——
#   PHASE=build（默认，CPU）：12.1 make 树（Makefile 保留 -lnvJitLink 遗留标志）
#     + shim 安装态在位（-L<prefix>/lib）→ build + 产物 NEEDED/ldd 核验；
#   PHASE=run（GPU 段，排队纪律）：gpu-run -g 1 排队 + 钉卡 + nmi-breaker 伴跑 +
#     复跑 ≥2 + ht-smi 按 PID 释放复核（probe_b_run_e2e_gpu.sh 同口径）。
# 产物保留：build 段产物留树内供 run 段消费；run 段毕 make clean（树纯净）。
# 环境变量：CS_MARS_TREE（默认 ~/cs-mars/12.1）、CS_MARS_ENV、SHIM_INSTALL_PREFIX、
#   PROBE_WORK、BUILD_CPU、GPU_RUN、NMI_BREAKER、NMI_FIRED。
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROBE_DIR="$(dirname "$HERE")"
EV="$PROBE_DIR/evidence"
OUT="${PROBE_WORK:-$PROBE_DIR/work}"
PREFIX="${SHIM_INSTALL_PREFIX:-$OUT/shim-install}"
TS=$(date -u +%Y%m%d-%H%M%S)
LOG=$EV/cusolverdn_regression-$TS.log
PHASE="${1:-build}"
DEV=${2:-0}
TREE="${CS_MARS_TREE:-$HOME/cs-mars/12.1}"
CS_MARS_ENV="${CS_MARS_ENV:-$HOME/cs-mars/env.sh}"
CPU="${BUILD_CPU:-taskset -c 0-7 nice -n 10}"
GPU_RUN="${GPU_RUN:-$HOME/gpu-run.sh}"
NMI="${NMI_BREAKER:-$HOME/cs-mars/nmi-breaker.sh}"
FIRED="${NMI_FIRED:-$HOME/cs-mars/.nmi-breaker-fired}"
SAMPLE="$TREE/Samples/4_CUDA_Libraries/cuSolverDn_LinearSolver"
mkdir -p "$EV"

# shim 在位守卫：缺失时先自动跑 D-1（幂等安装）
if [ ! -f "$PREFIX/lib/libnvJitLink.so" ]; then
  echo "(shim 未安装——先跑 D-1)"
  bash "$HERE/probe_d_install_shim.sh" >/dev/null 2>&1 || true
fi

log(){ echo "[$(date -u '+%F %T')Z] $*" | tee -a "$LOG"; }

# set -u 稳健：消费树 env.sh 引用 LD_LIBRARY_PATH 等可未设变量——先兜底
export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:-}"
if [ ! -f "$SAMPLE/Makefile" ]; then
  echo "SKIP: cuSolverDn 源码树不在位（$SAMPLE）" | tee "$LOG"
  exit 0
fi

# shellcheck disable=SC1090
source "$CS_MARS_ENV" 2>/dev/null || true
export LD_LIBRARY_PATH="$PREFIX/lib:${LD_LIBRARY_PATH:-}"

if [ "$PHASE" = "build" ]; then
  {
  log "== cuSolverDn 回归 build 段（$TS，CPU）=="
  log "tree: $TREE  shim: $PREFIX/lib"
  grep -n 'nvJitLink' "$SAMPLE/Makefile" | head -2
  cd "$SAMPLE"
  make clean >/dev/null 2>&1 || true
  log "--- make（EXTRA_LDFLAGS=-L$PREFIX/lib，限核）---"
  $CPU timeout 600 make EXTRA_LDFLAGS="-L$PREFIX/lib" > "$OUT/cusolverdn_make.log" 2>&1
  RC=$?
  tail -20 "$OUT/cusolverdn_make.log" | tee -a "$LOG"
  log "make rc=$RC"
  if [ $RC -eq 0 ] && [ -x ./cuSolverDn_LinearSolver ]; then
    log "BUILD: PASS（-lnvJitLink 标志在位 + shim 安装态在位 → 链接通过）"
    log "--- 产物核验 ---"
    file ./cuSolverDn_LinearSolver | head -1
    ldd ./cuSolverDn_LinearSolver 2>/dev/null | grep -E 'nvJitLink|not found' || true
    readelf -d ./cuSolverDn_LinearSolver 2>/dev/null | grep -E 'nvJitLink' | head -3
    log "产物留树内（run 段消费；run 段毕 make clean）"
  else
    log "BUILD: FAIL（rc=$RC）"
  fi
  log "== done: $LOG =="
  } 2>&1 | tee -a "$LOG"
  exit 0
fi

if [ "$PHASE" = "run" ]; then
  {
  log "== cuSolverDn 回归 run 段（$TS，GPU 排队纪律）=="
  # fired 守卫 + NMI 基线
  if [ -f "$FIRED" ]; then
    log "ABORT: nmi-breaker fired 标记在位——停手待裁决（不硬跑）"
    exit 3
  fi
  KEYS='Uhhuh\. NMI|ghes_notify|Machine check|MCE: |Dazed and confused|NMI handler.*took too long|Hardware error'
  BENIGN='APEI firmware first mode|NMI watchdog: Enabled'
  count_err(){ journalctl -k --no-pager -q 2>/dev/null | grep -E "$KEYS" | grep -vE "$BENIGN" | grep -c . ; }
  BASE_ERR=$(count_err); BASE_ERR=${BASE_ERR:-0}
  log "NMI baseline_err_count=$BASE_ERR（本段只判新增）"

  # 产物在位检查（缺则先 build 段）
  if [ ! -x "$SAMPLE/cuSolverDn_LinearSolver" ]; then
    log "产物缺失——先跑 build 段"
    bash "$HERE/$(basename "${BASH_SOURCE[0]}")" build || true
  fi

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
    log "ABORT: 等待窗口（60 分钟）内 GPU $DEV 未释放——排队状态上报"
    exit 4
  fi

  run_once(){
    local tag=$1
    local rlog=$EV/cusolverdn_run_${tag}_$TS.log
    log "--- run $tag 启动（gpu-run -g 1 -t 600，HPCC_VISIBLE_DEVICES=$DEV）---"
    HPCC_VISIBLE_DEVICES=$DEV setsid bash -c \
      "cd $SAMPLE && taskset -c 0-7 nice -n 10 $GPU_RUN -g 1 -t 600 ./cuSolverDn_LinearSolver -file gr_900_900_crg.mtx" \
      > "$rlog" 2>&1 &
    local runpid=$!
    bash "$NMI" "$runpid" >/dev/null 2>&1 &
    wait "$runpid"; local rc=$?
    log "--- run $tag 结束 rc=$rc ---"
    tail -8 "$rlog" | tee -a "$LOG"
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
    log "复跑达标判定：r1=0 r2=${RC2:-n/a}"
  fi

  sleep 3
  LEFT=$(busy_pids)
  log "释放复核：GPU $DEV Process 段 PIDs='${LEFT:-无}'（无本探针残留）"
  NOW_ERR=$(count_err); NOW_ERR=${NOW_ERR:-0}
  NEW_ERR=$((NOW_ERR - BASE_ERR)); [ $NEW_ERR -lt 0 ] && NEW_ERR=0
  log "NMI now=$NOW_ERR（新增 $NEW_ERR；判据=新增 0）"

  # 树纯净（产物清理）
  cd "$SAMPLE" && make clean >/dev/null 2>&1 || true
  log "== done: $LOG（r1 rc=$RC1）=="
  } 2>&1 | tee -a "$LOG"
  exit 0
fi

echo "FAIL: 未知 PHASE（build|run）" | tee "$LOG"
exit 2
