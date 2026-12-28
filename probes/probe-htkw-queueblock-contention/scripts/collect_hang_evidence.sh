#!/usr/bin/env bash
# collect_hang_evidence.sh — 挂起现场取证（无 sudo 口径）
# 用法：collect_hang_evidence.sh <pid> [输出文件]
# 采集：wchan / 线程数 / 逐线程 wchan+comm / 状态 / fd 中设备节点 / 网络连接 / 内核栈（若可读）
set -u
PID=${1:?usage: collect_hang_evidence.sh <pid> [outfile]}
OUT=${2:-/dev/stdout}
{
    echo "===== hang evidence for pid=$PID at $(date -u '+%F %T')Z ====="
    echo "--- ps ---"
    ps -o pid,ppid,pgid,stat,nlwp,wchan:32,etime,cmd -p "$PID" 2>/dev/null
    echo "--- /proc/$PID/wchan ---"
    cat "/proc/$PID/wchan" 2>/dev/null; echo
    echo "--- /proc/$PID/status (key fields) ---"
    grep -E "^(State|Threads|Name)" "/proc/$PID/status" 2>/dev/null
    echo "--- per-thread wchan/comm ---"
    for t in /proc/$PID/task/*; do
        tid=$(basename "$t")
        w=$(cat "$t/wchan" 2>/dev/null)
        c=$(cat "$t/comm" 2>/dev/null)
        s=$(awk '/^State/{print $2}' "$t/status" 2>/dev/null)
        echo "tid=$tid comm=$c state=$s wchan=$w"
    done | sort | uniq -c | sort -rn | head -40
    echo "--- wchan histogram (all threads) ---"
    for t in /proc/$PID/task/*/wchan; do cat "$t" 2>/dev/null; echo; done | sort | uniq -c | sort -rn
    echo "--- device node fds ---"
    ls -l "/proc/$PID/fd" 2>/dev/null | grep -E "htgpu|htcd|dri" || echo "(none)"
    echo "--- kernel stack (if readable) ---"
    cat "/proc/$PID/stack" 2>/dev/null | head -15 || echo "(not readable without sudo)"
    echo "--- network sockets ---"
    ss -tanp 2>/dev/null | grep "pid=$PID" || echo "(none)"
    echo "--- linked mars libs ---"
    grep -E "htc|htkw|hcruntime" "/proc/$PID/maps" 2>/dev/null | awk '{print $6}' | sort -u
} > "$OUT" 2>&1
echo "evidence written to $OUT"
