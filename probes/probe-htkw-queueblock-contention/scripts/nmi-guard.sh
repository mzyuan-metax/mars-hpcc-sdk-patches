#!/usr/bin/env bash
# nmi-guard.sh — 共享真机 NMI/硬件错误熔断伴跑（探针侧最小实现）
#
# 与 mars 生态 nmi-breaker 同口径（journalctl -k 关键字轮询），伴跑于
# 探针 run 脚本之上：检测到新增内核 NMI/硬件错误即终止目标进程组并存档。
# 用法：nmi-guard.sh <target-pid>   （后台运行；目标自然结束则自行退出）
set -u
TARGET=${1:?usage: nmi-guard.sh <target-pid>}
TS=$(date -u +%Y%m%d-%H%M%S)
LOG="${NMI_GUARD_LOG:-/tmp/nmi-guard-$TS.log}"
KEYS='Uhhuh\. NMI|ghes_notify|Machine check|MCE: |Dazed and confused|NMI handler.*took too long|Hardware error'
BENIGN='APEI firmware first mode|NMI watchdog: Enabled'
POLL=10

count_err(){ journalctl -k --no-pager -q 2>/dev/null | grep -E "$KEYS" | grep -vE "$BENIGN" | grep -c . || true; }

SEEN=$(count_err); SEEN=${SEEN:-0}
echo "[nmi-guard] start target=$TARGET baseline=$SEEN log=$LOG"
kill -0 "$TARGET" 2>/dev/null || { echo "[nmi-guard] target not alive"; exit 0; }

while kill -0 "$TARGET" 2>/dev/null; do
    sleep "$POLL"
    NOW=$(count_err); NOW=${NOW:-0}
    if [ "$NOW" -gt "$SEEN" ]; then
        {
          echo "[nmi-guard] FIRED at $(date -u '+%F %T')Z new_err=$((NOW-SEEN))"
          journalctl -k --no-pager -q 2>/dev/null | grep -E "$KEYS" | grep -vE "$BENIGN" | tail -20
          ht-smi 2>/dev/null | sed -n '/Process:/,$p' | head -20
          ps -o pid,ppid,pgid,stat,etime,cmd --ppid "$TARGET" -p "$TARGET" 2>/dev/null
        } >> "$LOG"
        # 进程组优先终止（目标为 setsid 组长时）；回退 PID
        kill -TERM -- "-$TARGET" 2>/dev/null || kill -TERM "$TARGET" 2>/dev/null
        sleep 2
        kill -KILL -- "-$TARGET" 2>/dev/null || kill -KILL "$TARGET" 2>/dev/null
        echo "[nmi-guard] terminated target $TARGET — see $LOG"
        exit 1
    fi
    SEEN=$NOW
done
echo "[nmi-guard] target exited normally"
