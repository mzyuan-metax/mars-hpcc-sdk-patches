#!/usr/bin/env bash
# probe_c1b_device_lib_injection.sh — 探针 C 第一步续测：IR 注入面的边界定界
#
# 背景：probe_c1 主矩阵判「.ll/.bc 主输入 → 拒绝」（走 host 路径/-offload-arch 忽略/
# -fatbc 静默无产物/设备 triple IR 崩 host 后端）。本脚本定界残余注入面：
#   D1  -hpcc-device-input=<源>        → 输出形态核定（实测=设备 fatbc bundle）
#   D2  -hpcc-device-input=<.ll/.bc>   → ARCv3 回退桩（IR 内容丢弃）复核
#   D3  -hpcc-device-lib=<.bc> 注入    → 槽位消费核定（最终 IR dump 对照）
#   D4  对照组：-x hpcc 真源 -fatbc    → 设备管线在位基线
# 纪律：CPU-only、零 GPU、timeout 防挂；产物落 work/（不入库）。
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROBE_DIR="$(dirname "$HERE")"
WORK="${PROBE_WORK:-$PROBE_DIR/work}"
EV="$PROBE_DIR/evidence"
HTCC="${HTCC:-/opt/hpcc/htgpu_llvm/bin/htcc}"
NM="${NM:-/opt/hpcc/htgpu_llvm/bin/llvm-nm}"
LOG="$EV/probe_c1b_$(date +%Y%m%d_%H%M%S).log"
mkdir -p "$WORK" "$EV"
: > "$LOG"

t() { local label="$1"; shift; local tmo="$1"; shift
  echo "===== [$label] =====" | tee -a "$LOG"
  echo "\$ timeout $tmo $*" | tee -a "$LOG"
  timeout "$tmo" "$@" >> "$LOG" 2>&1
  echo "----- rc=$?" | tee -a "$LOG"; echo | tee -a "$LOG"; }

note() { echo "NOTE: $*" | tee -a "$LOG"; }

echo "== 探针 C1b：IR 注入面定界（$(date -Is)）==" | tee -a "$LOG"

LL="$WORK/probe_c_min.ll"; BC="$WORK/probe_c_min.bc"
SRC="$PROBE_DIR/src/dev_kernel.cpp"   # 真设备源（probe_dev kernel，对照组用）
cp -f "$PROBE_DIR/src/probe_c_min.ll" "$LL"
[ -f "$BC" ] || /opt/hpcc/htgpu_llvm/bin/llvm-as "$LL" -o "$BC"

echo "--- D1：-hpcc-device-input=<真源> 输出形态 ---" | tee -a "$LOG"
t "D1-device-input-cpp" 90 "$HTCC" "-hpcc-device-input=$SRC" -c -o "$WORK/d1.o"
note "预期：输出=设备 fatbc bundle（非 ELF；与 -fatbc 产物同形态）"
file "$WORK/d1.o" 2>>"$LOG" | tee -a "$LOG"

echo "--- D2：-hpcc-device-input=<.ll/.bc> 回退行为复核 ---" | tee -a "$LOG"
t "D2-device-input-ll"  60 "$HTCC" "-hpcc-device-input=$LL" -c -o "$WORK/d2_ll.o"
t "D2-device-input-bc"  60 "$HTCC" "-hpcc-device-input=$BC" -c -o "$WORK/d2_bc.o"
note "预期：ARCv3 回退桩（仅 hcDeviceMemoryInfo；probe_add 不出现）"
$NM "$WORK/d2_ll.o" 2>/dev/null | head -3 | tee -a "$LOG"
readelf -h "$WORK/d2_bc.o" 2>/dev/null | grep Machine | tee -a "$LOG"

echo "--- D3：-hpcc-device-lib=<.bc> 注入槽位消费核定 ---" | tee -a "$LOG"
t "D3-lib-inject-emit-llvm" 120 "$HTCC" -x hpcc -offload-arch=htcore1000 "$SRC" \
    "--hpcc-device-lib-path=$WORK" "-hpcc-device-lib=probe_c_min.bc" \
    -emit-llvm -S -o "$WORK/d3_ir.ll"
t "D3-lib-inject-fatbc"     120 "$HTCC" -x hpcc -offload-arch=htcore1000 "$SRC" \
    "--hpcc-device-lib-path=$WORK" "-hpcc-device-lib=probe_c_min.bc" \
    -fkeep-device-symbols -fatbc -o "$WORK/d3.hcfb"
echo "--- D3 对照：无注入（默认 kernellib）最终 IR ---" | tee -a "$LOG"
t "D3-base-emit-llvm" 120 "$HTCC" -x hpcc -offload-arch=htcore1000 "$SRC" \
    -emit-llvm -S -o "$WORK/d3_base.ll"
note "判据：grep probe_add 三份产物——注入 IR 的普通函数若存活应出现；"
note "实测预期=0 命中（普通函数被 DCE/非 kernel 标记丢弃；槽位本身被消费——"
note "对照 d3_ir.ll 显著小于 d3_base.ll，因默认 kernellib 被替换）"
for f in d3_ir.ll d3_base.ll d3.hcfb; do
  printf "NOTE: %s probe_add hits=%s probe_dev hits=%s size=%s\n" "$f" \
    "$(grep -c probe_add "$WORK/$f" 2>/dev/null || echo NA)" \
    "$(grep -c probe_dev "$WORK/$f" 2>/dev/null || echo NA)" \
    "$(stat -c %s "$WORK/$f" 2>/dev/null || echo NA)" | tee -a "$LOG"
done

echo "--- D4：对照组 -x hpcc 设备管线在位 ---" | tee -a "$LOG"
t "D4-fatbc-baseline" 120 "$HTCC" -x hpcc -offload-arch=htcore1000 "$SRC" \
  -fatbc -o "$WORK/d4.hcfb"
note "预期：d4.hcfb 在位（设备管线基线；对比 D3 注入产物判 IR 消费与否）"
ls -la "$WORK"/d4.hcfb 2>/dev/null | tee -a "$LOG"

echo "== 证据落盘：$LOG =="
