#!/usr/bin/env bash
# probe_d_librtcx_check.sh — 探针 D-4：librtcx 类桩消费方兼容性核验（编译级）
#
# 口径（任务书）：librtcx JIT 默认禁用（LIBCUDF_JIT_ENABLED=false）不受影响——
# 核验并记录；patch_librtcx.py P4a/P4b 守护链接口径参考（nvJitLink target 链接
# if(TARGET ...) 守护 + nvrtc PCH 声明面 dlopen 解析）。不做 cudf 全量构建。
#
# 核验面：
#   1) 统一声明面（升级后桩头）下 librtcx 全 TU 语法检查（-fsyntax-only，
#      check_librtcx.sh 同口径；统一头置于 -I 最前覆盖 deps/mars-compat 旧桩）；
#   2) decltype 消费面：librtcx FOR_EACH_NVJITLINK_FUNC 14 函数符号引用面
#      grep 清单（全官方符号、零 nvJitLinkGetInfo 引用——GetInfo 移除依据）；
#   3) 链接级影响面（inline 语义移除实证）：直接调用 TU（check_nvjitlink_result
#      同构模式）——无 shim 链接 → undefined（预期失败）；shim 在位链接 → 过。
# 环境变量：CUDF_WORK（默认 ~/cudf-mars-work）、SHIM_INSTALL_PREFIX、PROBE_WORK。
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROBE_DIR="$(dirname "$HERE")"
REPO_ROOT="$(dirname "$(dirname "$PROBE_DIR")")"
OUT="${PROBE_WORK:-$PROBE_DIR/work}"
PREFIX="${SHIM_INSTALL_PREFIX:-$OUT/shim-install}"
UNIFIED_DIR="$REPO_ROOT/patches/mars-compat-headers"
CUDF_WORK="${CUDF_WORK:-$HOME/cudf-mars-work}"
EV="$PROBE_DIR/evidence"
TS=$(date -u +%Y%m%d-%H%M%S)
LOG=$EV/librtcx_check-$TS.log
mkdir -p "$EV" "$OUT"

# shim 在位守卫：缺失时先自动跑 D-1（幂等安装）
if [ ! -f "$PREFIX/lib/libnvJitLink.so" ]; then
  echo "(shim 未安装——先跑 D-1)"
  bash "$HERE/probe_d_install_shim.sh" >/dev/null 2>&1 || true
fi

{
echo "== 探针 D-4：librtcx 桩消费方兼容性核验（$TS）=="
echo "cudf-work: $CUDF_WORK  unified-header: $UNIFIED_DIR/nvJitLink.h"

RTX_SRC="$CUDF_WORK/deps/src/librtcx"
if [ ! -d "$RTX_SRC/src" ]; then
  echo "SKIP: librtcx 源树不在位（$RTX_SRC）"
  echo "== done: $LOG =="
  exit 0
fi

# ---------- 1) 全 TU 语法检查（统一声明面） ----------
echo; echo "--- [1] librtcx 全 TU 语法检查（统一声明面，-I 最前覆盖旧桩）---"
[ -d "$CUDF_WORK/deps/src/zstd" ] || { mkdir -p "$CUDF_WORK/deps/src/zstd" && tar xzf "$CUDF_WORK/deps/zstd.tar.gz" -C "$CUDF_WORK/deps/src/zstd" --strip-components=1; }
INC="-include $CUDF_WORK/deps/mars-compat/cccl_mars_builtins.h -I$UNIFIED_DIR -I$RTX_SRC/include -I$CUDF_WORK/deps/mars-compat -I$CUDF_WORK/deps/src/xxhash -I$CUDF_WORK/deps/src/zstd -I$CUDF_WORK/deps/src/zstd/lib -I$CUDF_WORK/deps/src/nvtx3/c/include -I$CUDF_WORK/deps/src/spdlog/include -I$HOME/fa-cudir/include -I/opt/hpcc/include -I/opt/hpcc/include/hcr -I/opt/hpcc/include/common -I/opt/hpcc/include/hctx"
fails=0
for f in "$RTX_SRC"/src/*.cpp; do
  out=$(taskset -c 0-7 nice -n 10 g++ -std=c++20 -fsyntax-only $INC "$f" 2>&1 | grep -E "error:" | head -2)
  if [ -n "$out" ]; then echo "== $f"; echo "$out"; fails=1; fi
done
[ $fails -eq 0 ] && echo "ALL LIBRTCX TUS SYNTAX-OK（统一声明面）" || echo "SYNTAX-FAIL（fails=$fails）"

# ---------- 2) decltype 消费面清单 ----------
echo; echo "--- [2] librtcx nvJitLink 符号引用面（decltype 消费）---"
echo "FOR_EACH_NVJITLINK_FUNC 清单（rtcx.cpp）："
sed -n '/#define FOR_EACH_NVJITLINK_FUNC/,/^$/p' "$RTX_SRC/src/rtcx.cpp" | grep "DO_IT" | head -20
echo "nvJitLinkGetInfo 引用数: $(grep -rc "nvJitLinkGetInfo\b" "$RTX_SRC/src/" "$RTX_SRC/include/" 2>/dev/null | grep -v ':0' | wc -l)（预期 0——GetInfo 移除依据）"
echo "非官方枚举引用（PTX_V1/OPTIXIR）: $(grep -rhoE "NVJITLINK_INPUT_(PTX_V1|OPTIXIR)" "$RTX_SRC/src/" "$RTX_SRC/include/" 2>/dev/null | wc -l)（预期 0）"

# ---------- 3) 链接级影响面（inline 语义移除实证） ----------
echo; echo "--- [3] 链接级影响面：直接调用 TU × 无/有 shim ---"
cat > "$OUT/rtcx_direct_call.c" <<'EOF'
/* check_nvjitlink_result 同构模式：直接调用 nvJitLink API（librtcx TU 形态） */
#include <nvJitLink.h>
#include <stddef.h>
void rtcx_direct_probe(nvJitLinkHandle handle) {
  size_t log_size = 0;
  nvJitLinkResult result = nvJitLinkGetErrorLogSize(handle, &log_size);
  if (result == NVJITLINK_SUCCESS && log_size > 0) {
    char *log = NULL;
    result = nvJitLinkGetErrorLog(handle, log);
    (void)result;
  }
}
EOF
gcc -O2 -Wall -I"$UNIFIED_DIR" -c "$OUT/rtcx_direct_call.c" -o "$OUT/rtcx_direct_call.o"
echo "TU 编译（统一声明面）: rc=$?"
LINK_MAIN="$OUT/rtcx_link_main.c"
cat > "$LINK_MAIN" <<'EOF'
extern void rtcx_direct_probe(void *h);
int main(void) { rtcx_direct_probe((void *)0); return 0; }
EOF
echo "--- 无 shim 链接（预期 FAIL：undefined symbol——声明面须链接 shim 库）---"
gcc "$LINK_MAIN" "$OUT/rtcx_direct_call.o" -o "$OUT/rtcx_link_nostub" >/dev/null 2>&1
RC_NO2=$?
echo "无 shim 链接 rc=$RC_NO2（预期非零）"
echo "--- shim 在位链接（预期 PASS）---"
gcc "$LINK_MAIN" "$OUT/rtcx_direct_call.o" -o "$OUT/rtcx_link_shim" \
  -L"$PREFIX/lib" -lnvJitLink -Wl,-rpath,"$PREFIX/lib" > "$OUT/shim_link.log" 2>&1
RC_YES=$?
head -3 "$OUT/shim_link.log" 2>/dev/null
echo "shim 链接 rc=$RC_YES（预期零）"

echo
if [ $fails -eq 0 ] && [ "$RC_NO2" -ne 0 ] && [ "$RC_YES" -eq 0 ]; then
  echo "RESULT: PASS（统一声明面编译级兼容 + 链接级影响面实证；JIT 默认禁用口径不受影响）"
else
  echo "RESULT: FAIL/需判读（syntax_fails=$fails nostub_rc=$RC_NO2 shim_rc=$RC_YES）"
fi
echo "== done: $LOG =="
} 2>&1 | tee "$LOG"
