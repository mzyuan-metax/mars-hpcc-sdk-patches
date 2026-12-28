#!/usr/bin/env bash
# run_probe.sh — 无设备 segfault 探针运行（两态对照）
#
# 态 A（缺陷复现态）：HC_VISIBLE_DEVICES="" 隐藏全部设备 → 预期 SIGSEGV（缺陷）
#                     或状态码优雅失败（已修复）
# 态 B（对照组）：设备可见 → 预期成功或优雅报错（不应段错误）
# 用法：bash run_probe.sh [evidence-dir]
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EVID="${1:-$HERE/evidence}"
TS=$(date -u +%Y%m%d-%H%M%S)
mkdir -p "$EVID"
BIN="$HERE/bin/hctlassex_no_device"

run_case(){ # $1=case $2..=env+cmd
    local case="$1"; shift
    local out="$EVID/$case-$TS.log"
    echo "== case $case: $* ==" | tee "$out"
    setsid "$@" >> "$out" 2>&1
    local rc=$?
    echo "== case $case rc=$rc $( [ $rc -ge 128 ] && echo "(signal $((rc-128)))" ) ==" | tee -a "$out"
    return 0
}

# 态 A：无可见设备（缺陷复现）
run_case "A-nogpu-segfault-repro" env HC_VISIBLE_DEVICES="" "$BIN"
# 态 A2：空字符串变体（部分枚举路径可能不同）
run_case "A2-empty-visible" env HC_VISIBLE_DEVICES="" "$BIN" --visible
# 态 B：设备可见对照（若机器有卡；无卡环境自动跳过说明）
if ht-smi 2>/dev/null | grep -q "Attached GPUs"; then
    run_case "B-device-visible-control" env -u HC_VISIBLE_DEVICES "$BIN" --visible
else
    echo "== case B skipped: no GPU on this host ==" | tee "$EVID/B-skipped-$TS.log"
fi

echo "== summary =="
grep -H -E "rc=|status=|Segfault|Segmentation" "$EVID"/*-"$TS".log 2>/dev/null || true
