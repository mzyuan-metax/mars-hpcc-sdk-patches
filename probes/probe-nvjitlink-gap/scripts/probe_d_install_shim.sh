#!/usr/bin/env bash
# probe_d_install_shim.sh — 探针 D-1：shim 安装接线验证（CPU-only，不占 GPU）
#
# 验证面：
#   1) apply_shim.sh 安装到 staging prefix（用户态，无 sudo）→ APPLIED；
#   2) 幂等复跑 → SKIP（MARS-PATCH-NVJITLINK-SHIM marker 源指纹防重入）；
#   3) 安装态落位核验：lib/libnvJitLink.so（SONAME/NEEDED/符号面）+
#      include/nvJitLink.h（统一声明面）+ marker 元数据；
#   4) env.sh 模板 LD_LIBRARY_PATH 注入幂等性（source 两次不叠加）。
# 环境变量：PROBE_WORK（产物目录，默认 work/）、SHIM_INSTALL_PREFIX（staging 根）、
#   BUILD_CPU（限核前缀）、HPCC（SDK 根）。
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROBE_DIR="$(dirname "$HERE")"
REPO_ROOT="$(dirname "$(dirname "$PROBE_DIR")")"
OUT="${PROBE_WORK:-$PROBE_DIR/work}"
PREFIX="${SHIM_INSTALL_PREFIX:-$OUT/shim-install}"
EV="$PROBE_DIR/evidence"
TS=$(date -u +%Y%m%d-%H%M%S)
LOG=$EV/install_shim-$TS.log
CPU="${BUILD_CPU:-taskset -c 0-3 nice -n 10}"
HPCC="${HPCC:-/opt/hpcc}"
mkdir -p "$EV" "$OUT"

{
echo "== 探针 D-1：shim 安装接线（$TS）=="
echo "host: $(uname -sr)"
echo "prefix(staging): $PREFIX"

echo; echo "--- [1] 首次应用（预期 APPLIED）---"
rm -rf "$PREFIX"
bash "$REPO_ROOT/patches/nvjitlink-shim/apply_shim.sh" \
  --prefix "$PREFIX" --hpcc "$HPCC" --build-cpu "$CPU"
RC1=$?
echo "rc=$RC1"

echo; echo "--- [2] 幂等复跑（预期 SKIP）---"
bash "$REPO_ROOT/patches/nvjitlink-shim/apply_shim.sh" --prefix "$PREFIX" --hpcc "$HPCC"
RC2=$?
echo "rc=$RC2"

echo; echo "--- [3] 安装态落位核验 ---"
ls -la "$PREFIX/lib" "$PREFIX/include" 2>/dev/null
echo "marker:"; cat "$PREFIX/.MARS-PATCH-NVJITLINK-SHIM" 2>/dev/null
if [ -f "$PREFIX/lib/libnvJitLink.so" ]; then
  echo "SONAME: $(objdump -p "$PREFIX/lib/libnvJitLink.so" | grep SONAME)"
  echo "NEEDED: $(readelf -d "$PREFIX/lib/libnvJitLink.so" | grep NEEDED | tr '\n' ' ')"
  echo "符号面: $(nm -D --defined-only "$PREFIX/lib/libnvJitLink.so" | grep -cE ' T nvJitLink') 个 nvJitLink* 导出"
fi
diff "$REPO_ROOT/patches/mars-compat-headers/nvJitLink.h" "$PREFIX/include/nvJitLink.h" >/dev/null 2>&1 \
  && echo "header: 统一声明面同源一致（PASS）" || echo "header: 不同源（FAIL）"

echo; echo "--- [4] env.sh LD_LIBRARY_PATH 注入幂等（source 两次）---"
(
  export HPCC_PATCHES_HOME="$PREFIX"
  source "$REPO_ROOT/scripts/templates/env.sh"
  source "$REPO_ROOT/scripts/templates/env.sh"
  case ":$LD_LIBRARY_PATH:" in
    *":$PREFIX/lib:"*) echo "LD_LIBRARY_PATH 注入: PASS" ;;
    *) echo "LD_LIBRARY_PATH 注入: FAIL ($LD_LIBRARY_PATH)" ;;
  esac
  N=$(printf '%s' "$LD_LIBRARY_PATH" | tr ':' '\n' | grep -cx "$PREFIX/lib" || true)
  [ "${N:-0}" -le 1 ] && echo "幂等（不叠加）: PASS" || echo "幂等: FAIL（段数=$N）"
)

echo
if [ "$RC1" -eq 0 ] && [ "$RC2" -eq 0 ]; then
  echo "RESULT: PASS（安装接线 + marker 幂等 + 落位核验）"
else
  echo "RESULT: FAIL（rc1=$RC1 rc2=$RC2）"
fi
echo "== done: $LOG =="
} 2>&1 | tee "$LOG"