#!/usr/bin/env bash
# probe_c1_htcc_ir_input.sh — 探针 C 第一步：htcc 是否接受 .ll/.bc 作设备输入
#
# 核心问题：htcc 有无 IR 级入口（NVVM/libNVVM 等价承载的生死判）。
# 矩阵：.ll / 自建 .bc / SDK 自带 kernellib.bc × 默认输入 / -x ir / -hpcc-device-input= /
#       -input-is-device / 设备编译选项（-offload-arch=htcore1000 × -c/-fatbc/-device-bc）。
# 纪律：CPU-only、零 GPU、单用例限核、timeout 防挂；产物落 work/（不入库）。
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROBE_DIR="$(dirname "$HERE")"
WORK="${PROBE_WORK:-$PROBE_DIR/work}"
EV="$PROBE_DIR/evidence"
HTCC="${HTCC:-/opt/hpcc/htgpu_llvm/bin/htcc}"
LLVMAS="${LLVMAS:-/opt/hpcc/htgpu_llvm/bin/llvm-as}"
SDKBC_SRC="${SDKBC_SRC:-/opt/hpcc/lib/hpcc_htcore1000_kernellib.bc}"
LOG="$EV/probe_c1_$(date +%Y%m%d_%H%M%S).log"
mkdir -p "$WORK" "$EV"
: > "$LOG"

t() {  # t <label> <timeout_s> <cmd...>
  local label="$1"; shift
  local tmo="$1"; shift
  echo "===== [$label] =====" | tee -a "$LOG"
  echo "\$ timeout $tmo $*" | tee -a "$LOG"
  timeout "$tmo" "$@" >> "$LOG" 2>&1
  local rc=$?
  echo "----- rc=$rc" | tee -a "$LOG"
  echo
}

echo "== 探针 C 第一步：htcc IR 输入接受性（$(date -Is)）==" | tee -a "$LOG"

LL="$WORK/probe_c_min.ll"
BC="$WORK/probe_c_min.bc"
SDKBC="$WORK/sdk_kernellib.bc"

# 准备：最小设备 IR 样本（入库 fixture）+ 自建 .bc + SDK kernellib 拷贝
cp -f "$PROBE_DIR/src/probe_c_min.ll" "$LL"
"$LLVMAS" "$LL" -o "$BC" 2>> "$LOG"; echo "llvm-as rc=$?" | tee -a "$LOG"
cp -f "$SDKBC_SRC" "$SDKBC" 2>> "$LOG"; echo "sdk kernellib copy rc=$?" | tee -a "$LOG"

echo "--- 组 1：.ll 输入 ---" | tee -a "$LOG"
t "C1a-default"        60 "$HTCC" "$LL" -c -o "$WORK/c1a.o"
t "C1b-x-ir"           60 "$HTCC" -x ir "$LL" -c -o "$WORK/c1b.o"
t "C1c-x-ir-arch-c"    60 "$HTCC" -x ir -offload-arch=htcore1000 "$LL" -c -o "$WORK/c1c.o"
t "C1d-x-ir-arch-fatbc" 60 "$HTCC" -x ir -offload-arch=htcore1000 "$LL" -fatbc -o "$WORK/c1d.hcfb"
t "C1e-x-ir-arch-devicebc" 60 "$HTCC" -x ir -offload-arch=htcore1000 "$LL" -device-bc -o "$WORK/c1e.bc"
t "C1f-hpcc-device-input" 60 "$HTCC" "-hpcc-device-input=$LL" -c -o "$WORK/c1f.o"
t "C1g-input-is-device" 60 "$HTCC" -input-is-device "$LL" -c -o "$WORK/c1g.o"
t "C1h-x-ir-emit-llvm"  60 "$HTCC" -x ir "$LL" -emit-llvm -S -o "$WORK/c1h.ll"

echo "--- 组 2：自建 .bc 输入 ---" | tee -a "$LOG"
t "C2a-default"        60 "$HTCC" "$BC" -c -o "$WORK/c2a.o"
t "C2b-x-ir"           60 "$HTCC" -x ir "$BC" -c -o "$WORK/c2b.o"
t "C2c-x-ir-arch-fatbc" 60 "$HTCC" -x ir -offload-arch=htcore1000 "$BC" -fatbc -o "$WORK/c2c.hcfb"
t "C2d-hpcc-device-input" 60 "$HTCC" "-hpcc-device-input=$BC" -c -o "$WORK/c2d.o"

echo "--- 组 3：SDK 自带 kernellib.bc（真设备 IR）---" | tee -a "$LOG"
t "C3a-default"        120 "$HTCC" "$SDKBC" -c -o "$WORK/c3a.o"
t "C3b-x-ir"           120 "$HTCC" -x ir "$SDKBC" -c -o "$WORK/c3b.o"
t "C3c-x-ir-arch-fatbc" 180 "$HTCC" -x ir -offload-arch=htcore1000 "$SDKBC" -fatbc -o "$WORK/c3c.hcfb"

echo "--- 对照组：正常源文件编译 sanity ---" | tee -a "$LOG"
cat > "$WORK/sanity.cpp" <<'EOF'
int main() { return 0; }
EOF
t "CTRL-cpp"           60 "$HTCC" "$WORK/sanity.cpp" -o "$WORK/sanity"

echo "== 产物清单 ==" | tee -a "$LOG"
ls -la "$WORK"/c1* "$WORK"/c2* "$WORK"/c3* "$WORK"/sanity 2>/dev/null | tee -a "$LOG"
echo "== 证据落盘：$LOG =="
