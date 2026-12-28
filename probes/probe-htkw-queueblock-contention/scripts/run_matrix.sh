#!/usr/bin/env bash
# run_matrix.sh — htkw queue block 争用边界定界矩阵（真机执行）
#
# 矩阵维度：争用时机（无 holder / holder 静置 / holder 忙）×
#           操作类型（ctx/stream/mem/memcpy/sync/exit/teardown/reset/htkw 直调）×
#           设备（同卡争用 / 跨卡对照）。
#
# 用法：
#   bash run_matrix.sh [--device N] [--evidence DIR] [--cells a,b,c]
#                      [--quick] [--wait-idle-min M] [--holder-hold S]
# 默认 --device 0；evidence 默认 <probe>/evidence。
# 纪律：开跑前 ht-smi 复核目标卡无外部进程；结束按 PID kill holder 并复核。
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$HERE/bin"
DEV=0
EVID="$HERE/evidence"
CELLS=""
QUICK=0
WAIT_IDLE_MIN=0
HOLDER_HOLD=300
HOLDER_ALLOC_MB=256
CHURN_TIMEOUT_DEFAULT=90
HANG_TIMEOUT=240          # 挂起观测窗（覆盖 ~15 次 ×10.24s 重试 + 余量）

while [ $# -gt 0 ]; do
    case "$1" in
        --device) DEV="$2"; shift 2;;
        --evidence) EVID="$2"; shift 2;;
        --cells) CELLS="${2//,/ }"; shift 2;;
        --quick) QUICK=1; shift;;
        --wait-idle-min) WAIT_IDLE_MIN="$2"; shift 2;;
        --holder-hold) HOLDER_HOLD="$2"; shift 2;;
        --holder-alloc-mb) HOLDER_ALLOC_MB="$2"; shift 2;;
        *) echo "unknown arg: $1"; exit 1;;
    esac
done
TS=$(date -u +%Y%m%d-%H%M%S)
EVID="$EVID/run-$TS-dev$DEV"
mkdir -p "$EVID"
SUMMARY="$EVID/summary.tsv"
printf "cell\tholder\tcmd\trc\telapsed_s\ttype21_lines\tretry_lines\thang\tverdict\n" > "$SUMMARY"

log(){ echo "[run_matrix $(date -u '+%T')] $*"; }

gpu_procs_on(){ # $1=dev ordinal → 该卡上的进程 PID 列表（空=空闲）
    # ht-smi Process 段行格式: "|  <gpu>  <pid>  <name>  <mem> |"
    ht-smi 2>/dev/null | sed -n '/Process:/,/End of Log/p' \
        | tr -s ' ' | tr -d '|' \
        | awk -v d="$1" '$1==d && $2 ~ /^[0-9]+$/ { print $2 }'
}

wait_idle(){ # $1=dev
    local waited=0
    while true; do
        local pids; pids=$(gpu_procs_on "$1")
        [ -z "$pids" ] && return 0
        if [ "$WAIT_IDLE_MIN" -le 0 ]; then
            log "device $1 busy (pids: $pids) — wait-idle disabled, aborting"
            return 1
        fi
        if [ "$waited" -ge $((WAIT_IDLE_MIN*60)) ]; then
            log "device $1 still busy after ${WAIT_IDLE_MIN}min — aborting"
            return 1
        fi
        log "device $1 busy (pids: $pids) — waiting... (${waited}s/${WAIT_IDLE_MIN}min)"
        sleep 60; waited=$((waited+60))
    done
}

start_holder(){ # $1=mode(idle|busy) $2=dev → 设置 HOLDER_PID/HOLDER_LOG
    local mode="$1" dev="$2"
    HOLDER_LOG="$EVID/holder-$mode-dev$dev-$(date -u +%H%M%S)-$$.log"
    local extra=""
    [ "$mode" = "busy" ] && extra="--busy"
    setsid "$BIN/holder" --device "$dev" --hold-secs "$HOLDER_HOLD" --alloc-mb "$HOLDER_ALLOC_MB" $extra --quiet \
        > "$HOLDER_LOG" 2>&1 &
    HOLDER_PID=$!
    # 等待上下文就绪（判据 = initial memcpy done；出现 type:21 重试即判失败）
    local i
    for i in $(seq 1 60); do
        grep -q "initial memcpy done" "$HOLDER_LOG" 2>/dev/null && break
        grep -q "type:21" "$HOLDER_LOG" 2>/dev/null && { log "holder($mode) hit type:21 during setup — contention already present"; break; }
        kill -0 "$HOLDER_PID" 2>/dev/null || break
        sleep 1
    done
    if ! grep -q "initial memcpy done" "$HOLDER_LOG" 2>/dev/null; then
        log "holder($mode) NOT ready:"; tail -5 "$HOLDER_LOG" 2>/dev/null
        kill -TERM "$HOLDER_PID" 2>/dev/null   # 防泄漏：失败即收
        sleep 2; kill -KILL "$HOLDER_PID" 2>/dev/null
        wait "$HOLDER_PID" 2>/dev/null
        HOLDER_PID=""
        return 1
    fi
    log "holder($mode) pid=$HOLDER_PID ready on dev$dev (log $(basename "$HOLDER_LOG"))"
    return 0
}

stop_holder(){
    [ -z "${HOLDER_PID:-}" ] && return 0
    kill -0 "$HOLDER_PID" 2>/dev/null || { HOLDER_PID=""; return 0; }
    log "stopping holder pid=$HOLDER_PID"
    kill -TERM "$HOLDER_PID" 2>/dev/null
    local i
    for i in $(seq 1 15); do kill -0 "$HOLDER_PID" 2>/dev/null || break; sleep 1; done
    kill -KILL "$HOLDER_PID" 2>/dev/null
    wait "$HOLDER_PID" 2>/dev/null
    HOLDER_PID=""
}

run_under_observation(){ # $1=timeout_s $2..=cmd → RC/ELAPSED 全局；挂起时取证
    local tmo="$1"; shift
    local out="$EVID/$(basename "$1" 2>/dev/null || echo cmd)-obs.log"
    : > "$out"
    local t0=$(date +%s)
    setsid "$@" >> "$out" 2>&1 &
    local pid=$!
    local rc=""
    while kill -0 "$pid" 2>/dev/null; do
        local now=$(date +%s)
        if [ $((now-t0)) -ge "$tmo" ]; then
            log "  pid=$pid still alive at ${tmo}s — collecting hang evidence"
            bash "$HERE/scripts/collect_hang_evidence.sh" "$pid" \
                "$EVID/hang-evidence-$(basename "$0" .sh)-$TS-$pid.txt" >> "$out" 2>&1
            kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null
            sleep 8
            kill -KILL -- "-$pid" 2>/dev/null || kill -KILL "$pid" 2>/dev/null
            rc=124
            break
        fi
        sleep 1
    done
    wait "$pid" 2>/dev/null; rc=$?
    [ "$rc" -gt 128 ] && rc=124   # 信号致死统一记 124 口径（观测窗强杀）
    ELAPSED=$(( $(date +%s) - t0 ))
    OBS_RC=$rc
    OBS_PID=$pid
}

count_pat(){ grep -c "$1" "$2" 2>/dev/null || true; }

run_cell(){ # $1=cell_id $2=holder_mode(none|idle|busy) $3=devA $4=timeout $5..=cmd
    local cell="$1" hmode="$2" hdev="$3" tmo="$4"; shift 4
    log "== CELL $cell (holder=$hmode timeout=${tmo}s) =="
    if [ "$hmode" != "none" ] && [ "$hdev" != "$DEV" ]; then
        wait_idle "$hdev" || { echo "$cell" >> "$EVID/aborted"; return; }
    fi
    wait_idle "$DEV" || { echo "$cell" >> "$EVID/aborted"; return; }

    HOLDER_PID=""
    if [ "$hmode" != "none" ]; then
        start_holder "$hmode" "$hdev" || { echo "$cell" >> "$EVID/aborted"; return; }
        sleep 2
    fi

    local out="$EVID/$cell.log"
    run_under_observation "$tmo" "$@"
    # run_under_observation 写 obs 文件；统一改名归档
    mv "$EVID/$(basename "$1" 2>/dev/null || echo cmd)-obs.log" "$out" 2>/dev/null || true

    local t21 retry hang="no" verdict="?"
    t21=$(count_pat "type:21" "$out")
    retry=$(count_pat "Retrying" "$out")
    grep -q "hang evidence for pid" "$out" 2>/dev/null && hang="yes"
    if [ "$hang" = "yes" ]; then verdict="HANG"
    elif [ "${t21:-0}" -gt 0 ] || [ "${retry:-0}" -gt 0 ]; then verdict="TYPE21-RETRY"
    else verdict="CLEAN"; fi

    printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n" \
        "$cell" "$hmode" "$*" "${OBS_RC:-?}" "$ELAPSED" "${t21:-0}" "${retry:-0}" "$hang" "$verdict" >> "$SUMMARY"
    log "  $cell → rc=${OBS_RC:-?} elapsed=${ELAPSED}s type21=${t21:-0} retry=${retry:-0} hang=$hang verdict=$verdict"

    stop_holder
    sleep 2
    local left; left=$(gpu_procs_on "$DEV")
    [ -n "$left" ] && log "  WARNING: dev$DEV still has procs after cleanup: $left"
}

# ---------------- 矩阵定义 ----------------
# cell: holder_mode holder_dev timeout 命令...
# 同卡争用 = holder 与 churn 同 DEV；跨卡对照 = holder 在另一张卡。
OTHER_DEV=$(( (DEV + 1) % 2 ))
# hctlassEx 探针（已实证的 type:21 teardown 重试风暴载体，见 probe-noh-device-segfault）
HCTLASS_EX_BIN="${HCTLASS_EX_BIN:-$HERE/../probe-noh-device-segfault/bin/hctlassex_no_device}"

ALL_CELLS="M00-baseline-exit
M01-ctx-idleholder
M02-stream-idleholder
M03-mem-idleholder
M04-memcpy-idleholder
M05-sync-idleholder
M06-exit-idleholder
M07-exit-busyholder
M08-teardown-idleholder
M09-reset-idleholder
M10-exit-crossdevice
M11-htkw-direct-occupied
M12-htkw-direct-free
M13-htkw-direct-types-free
M14-hctlassex-exit-idleholder
M15-hctlassex-exit-noholder
M16-multicontext-exit
M17-exithard-idleholder
M18-heavy-exit
M19-heavy-exithard
M20-heavy-hctlassex
M21-heavy-busy-exit"

QUICK_CELLS="M00-baseline-exit
M06-exit-idleholder
M08-teardown-idleholder
M11-htkw-direct-occupied
M12-htkw-direct-free
M14-hctlassex-exit-idleholder
M17-exithard-idleholder"

[ "$QUICK" = "1" ] && CELLS="$QUICK_CELLS"
[ -z "$CELLS" ] && CELLS="$ALL_CELLS"
MULTI_HOLDERS=""

log "matrix start: dev=$DEV evidence=$EVID cells=$(echo "$CELLS" | tr '\n' ' ')"
# NMI 熔断伴跑（本 run 的 setsid 组长 = 本脚本进程组）
if command -v journalctl >/dev/null 2>&1; then
    bash "$HERE/scripts/nmi-guard.sh" $$ >> "$EVID/nmi-guard.log" 2>&1 &
    NMIGUARD_PID=$!
    trap 'kill "$NMIGUARD_PID" 2>/dev/null' EXIT
fi

for cell in $CELLS; do
    case "$cell" in
        M00-baseline-exit)        run_cell "$cell" none   "$DEV" 90  "$BIN/churn" --op exit --device "$DEV" --tag "$cell" --work-mb 64 ;;
        M01-ctx-idleholder)       run_cell "$cell" idle   "$DEV" 90  "$BIN/churn" --op ctx --device "$DEV" --tag "$cell" --iters 20 ;;
        M02-stream-idleholder)    run_cell "$cell" idle   "$DEV" 90  "$BIN/churn" --op stream --device "$DEV" --tag "$cell" --iters 50 ;;
        M03-mem-idleholder)       run_cell "$cell" idle   "$DEV" 90  "$BIN/churn" --op mem --device "$DEV" --tag "$cell" --iters 50 --work-mb 64 ;;
        M04-memcpy-idleholder)    run_cell "$cell" idle   "$DEV" 90  "$BIN/churn" --op memcpy --device "$DEV" --tag "$cell" --iters 20 --work-mb 64 ;;
        M05-sync-idleholder)      run_cell "$cell" idle   "$DEV" 90  "$BIN/churn" --op sync --device "$DEV" --tag "$cell" --iters 10 ;;
        M06-exit-idleholder)      run_cell "$cell" idle   "$DEV" "$HANG_TIMEOUT" "$BIN/churn" --op exit --device "$DEV" --tag "$cell" --work-mb 64 ;;
        M07-exit-busyholder)      run_cell "$cell" busy   "$DEV" "$HANG_TIMEOUT" "$BIN/churn" --op exit --device "$DEV" --tag "$cell" --work-mb 64 ;;
        M08-teardown-idleholder)  run_cell "$cell" idle   "$DEV" "$HANG_TIMEOUT" "$BIN/churn" --op teardown --device "$DEV" --tag "$cell" --work-mb 64 ;;
        M09-reset-idleholder)     run_cell "$cell" idle   "$DEV" "$HANG_TIMEOUT" "$BIN/churn" --op reset --device "$DEV" --tag "$cell" --work-mb 64 ;;
        M10-exit-crossdevice)     run_cell "$cell" idle   "$OTHER_DEV" "$HANG_TIMEOUT" "$BIN/churn" --op exit --device "$DEV" --tag "$cell" --work-mb 64 ;;
        M11-htkw-direct-occupied) run_cell "$cell" idle   "$DEV" 150 "$BIN/handle_probe" --type 21 --attempts 3 ;;
        M12-htkw-direct-free)     run_cell "$cell" none   "$DEV" 150 "$BIN/handle_probe" --type 21 --attempts 3 ;;
        M13-htkw-direct-types-free)
            run_cell "$cell" none "$DEV" 200 bash -c "for t in 1 2 21 22; do echo '--- type '\$t; '$BIN/handle_probe' --type \$t --attempts 1; done" ;;
        M14-hctlassex-exit-idleholder)
            run_cell "$cell" idle "$DEV" 420 "$HCTLASS_EX_BIN" ;;
        M15-hctlassex-exit-noholder)
            run_cell "$cell" none "$DEV" 420 "$HCTLASS_EX_BIN" ;;
        # ---- 重量级争用对照（M17-M21）：最小 holder 全格 CLEAN 后，检验
        # 「大显存预留/重运行时足迹」才是 type:21 争用的充分条件 ----
        M17-exithard-idleholder)
            HOLDER_ALLOC_MB=256
            run_cell "$cell" idle "$DEV" "$HANG_TIMEOUT" "$BIN/churn" --op hard --device "$DEV" --tag "$cell" --work-mb 64
            HOLDER_ALLOC_MB=256 ;;
        M18-heavy-exit)
            HOLDER_ALLOC_MB=51200
            run_cell "$cell" idle "$DEV" "$HANG_TIMEOUT" "$BIN/churn" --op exit --device "$DEV" --tag "$cell" --work-mb 64
            HOLDER_ALLOC_MB=256 ;;
        M19-heavy-exithard)
            HOLDER_ALLOC_MB=51200
            run_cell "$cell" idle "$DEV" "$HANG_TIMEOUT" "$BIN/churn" --op hard --device "$DEV" --tag "$cell" --work-mb 64
            HOLDER_ALLOC_MB=256 ;;
        M20-heavy-hctlassex)
            HOLDER_ALLOC_MB=51200
            run_cell "$cell" idle "$DEV" 420 "$HCTLASS_EX_BIN"
            HOLDER_ALLOC_MB=256 ;;
        M21-heavy-busy-exit)
            HOLDER_ALLOC_MB=51200
            run_cell "$cell" busy "$DEV" "$HANG_TIMEOUT" "$BIN/churn" --op exit --device "$DEV" --tag "$cell" --work-mb 64
            HOLDER_ALLOC_MB=256 ;;
        M16-multicontext-exit)
            # 多上下文争用：先顺序建 K=3 个已就绪 holder（各自 ctx+alloc 完成），
            # 再跑 churn exit——检验「活动上下文在位（established）」而非「创建并发」
            M16_OK=1
            for k in 1 2 3; do
                if ! start_holder idle "$DEV"; then M16_OK=0; break; fi
                MULTI_HOLDERS="$MULTI_HOLDERS $HOLDER_PID"
                HOLDER_PID=""
                sleep 1
            done
            if [ "$M16_OK" != "1" ]; then
                echo "$cell" >> "$EVID/aborted"
                for hp in $MULTI_HOLDERS; do kill -TERM "$hp" 2>/dev/null; done
                sleep 3
                for hp in $MULTI_HOLDERS; do kill -0 "$hp" 2>/dev/null && kill -KILL "$hp" 2>/dev/null; done
                MULTI_HOLDERS=""
                continue
            fi
            M16_OUT="$EVID/$cell.log"
            run_under_observation "$HANG_TIMEOUT" "$BIN/churn" --op exit --device "$DEV" --tag "$cell" --work-mb 64
            mv "$EVID/churn-obs.log" "$M16_OUT" 2>/dev/null || true
            M16_T21=$(count_pat "type:21" "$M16_OUT")
            M16_RETRY=$(count_pat "Retrying" "$M16_OUT")
            M16_HANG="no"; M16_VERDICT="?"
            grep -q "hang evidence for pid" "$M16_OUT" 2>/dev/null && M16_HANG="yes"
            if [ "$M16_HANG" = "yes" ]; then M16_VERDICT="HANG"
            elif [ "${M16_T21:-0}" -gt 0 ]; then M16_VERDICT="TYPE21-RETRY"
            else M16_VERDICT="CLEAN"; fi
            printf "%s\tmulti3\tchurn --op exit\t%s\t%s\t%s\t%s\t%s\t%s\n" \
                "$cell" "${OBS_RC:-?}" "$ELAPSED" "${M16_T21:-0}" "${M16_RETRY:-0}" "$M16_HANG" "$M16_VERDICT" >> "$SUMMARY"
            log "  $cell → rc=${OBS_RC:-?} elapsed=${ELAPSED}s type21=${M16_T21:-0} hang=$M16_HANG verdict=$M16_VERDICT"
            for hp in $MULTI_HOLDERS; do kill -TERM "$hp" 2>/dev/null; done
            sleep 5
            for hp in $MULTI_HOLDERS; do kill -0 "$hp" 2>/dev/null && kill -KILL "$hp" 2>/dev/null; done
            MULTI_HOLDERS=""
            ;;
        *) log "unknown cell $cell — skip";;
    esac
done

log "matrix done. summary:"
column -t -s $'\t' "$SUMMARY" 2>/dev/null || cat "$SUMMARY"
