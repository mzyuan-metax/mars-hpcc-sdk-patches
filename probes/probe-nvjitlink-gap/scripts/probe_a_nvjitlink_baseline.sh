#!/usr/bin/env bash
# probe_a_nvjitlink_baseline.sh — 探针 A：nvJitLink 现状复现三态基线（GAPS #24）
#
# 注（桩头升级后口径，生产化 2026-12-27）：本脚本为**升级前 inline 桩基线快照**
#   （evidence/probe_a_*.log 已入库）。桩头已升级为「声明面 + 官方枚举」（与
#   libnvJitLink.so shim 配套）——A3「inline 桩不链接」形态随之失效（声明面
#   消费方须链接 shim 库；未链接 = 链接期 undefined symbol 显式失败）。
#   升级后消费方形态的验证载体 = 探针 D（probe_d_*，安装态消费面）。
#   重跑本脚本时 A3 构建失败属预期口径变化，非回归。
#
# 三态：
#   A1 无头桩          → 预期 nvJitLink.h file not found（复现台账 jitLto 编译失败）
#   A2 头桩在位        → 编译过；-lnvJitLink 链接失败（cu-bridge conf.json 无处理，预期）
#   A3 inline 桩不链接 → 编译过 + CPU 侧运行 → 各调用返回 ERROR_LIBRARY(-2)（显式失败）
#
# 口径：本地 htcc（/opt/hpcc/htgpu_llvm/bin/htcc）为主，g++ 对照，cu-bridge cucc 链接面。
# 纪律：CPU-only、不占 GPU、产物落 work/（不入库）。
# 用法：bash probe_a_nvjitlink_baseline.sh
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROBE_DIR="$(dirname "$HERE")"
REPO_ROOT="$(dirname "$(dirname "$PROBE_DIR")")"
WORK="${PROBE_WORK:-$PROBE_DIR/work}"
EV="$PROBE_DIR/evidence"
STUB_DIR="$REPO_ROOT/patches/mars-compat-headers"
SRC="$PROBE_DIR/src/probe_a_consumer.cpp"
HTCC="${HTCC:-/opt/hpcc/htgpu_llvm/bin/htcc}"
CUBRIDGE="${CUBRIDGE:-/opt/hpcc/tools/cu-bridge/bin}"
export HPCC_PATH="${HPCC_PATH:-/opt/hpcc}"
export CUCC_PATH="${CUCC_PATH:-/opt/hpcc/tools/cu-bridge}"
LOG="$EV/probe_a_$(date +%Y%m%d_%H%M%S).log"
mkdir -p "$WORK" "$EV"

: > "$LOG"
run() {  # run <label> <cmd...>
  local label="$1"; shift
  echo "===== [$label] =====" | tee -a "$LOG"
  echo "\$ $*" | tee -a "$LOG"
  "$@" 2>&1 | tee -a "$LOG"
  local rc=${PIPESTATUS[0]}
  echo "----- rc=$rc" | tee -a "$LOG"
  return 0
}

echo "== 探针 A：nvJitLink 三态基线（$(date -Is)）==" | tee -a "$LOG"
echo "host: $(uname -sr)  g++: $(g++ --version | head -1)" | tee -a "$LOG"
echo "htcc: $($HTCC --version 2>/dev/null | head -2 | tr '\n' ' ')" | tee -a "$LOG"
echo "stub: $STUB_DIR/nvJitLink.h ($(md5sum "$STUB_DIR/nvJitLink.h" | cut -d' ' -f1))" | tee -a "$LOG"

# ---------- A1：无头桩（预期 file not found） ----------
echo; echo "--- A1 无头桩 ---"
run "A1-htcc-nostub"   "$HTCC" "$SRC" -o "$WORK/probe_a_nostub_htcc"
run "A1-gxx-nostub"    g++ "$SRC" -o "$WORK/probe_a_nostub_gxx"

# ---------- A2：头桩在位（编译过 + 链接失败） ----------
echo; echo "--- A2 头桩在位 ---"
run "A2-htcc-compile"  "$HTCC" "-I$STUB_DIR" -c "$SRC" -o "$WORK/probe_a_stub.o"
run "A2-gxx-compile"   g++ "-I$STUB_DIR" -c "$SRC" -o "$WORK/probe_a_stub_gxx.o"
run "A2-htcc-link-lnvJitLink" "$HTCC" "$WORK/probe_a_stub.o" -lnvJitLink -o "$WORK/probe_a_link_htcc"
run "A2-gxx-link-lnvJitLink"  g++ "$WORK/probe_a_stub_gxx.o" -lnvJitLink -o "$WORK/probe_a_link_gxx"
run "A2-cubridge-cucc-link" env HPCC_PATH="$HPCC_PATH" CUCC_PATH="$CUCC_PATH" \
    "$CUBRIDGE/cucc" "$WORK/probe_a_stub.o" -lnvJitLink -o "$WORK/probe_a_link_cucc"

# ---------- A3：inline 桩不链接路径（CPU 侧运行行为） ----------
echo; echo "--- A3 inline 桩不链接 ---"
run "A3-htcc-build" "$HTCC" "-I$STUB_DIR" "$SRC" -o "$WORK/probe_a_inline_htcc"
run "A3-gxx-build"  g++ "-I$STUB_DIR" "$SRC" -o "$WORK/probe_a_inline_gxx"
run "A3-htcc-run"   "$WORK/probe_a_inline_htcc"
run "A3-gxx-run"    "$WORK/probe_a_inline_gxx"

echo; echo "== 证据落盘：$LOG =="
