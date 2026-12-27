#!/usr/bin/env bash
# probe_d_findlibrary_cmake.sh — 探针 D-2：cmake find_library 集成验证（CPU-only）
#
# 两个载体：
#   A) 最小载体（src/cmake_findlib/）：find_path(nvJitLink.h) +
#      find_library(NVJITLINK nvJitLink) -DCMAKE_PREFIX_PATH=<安装根> →
#      命中 + 编译 + 链接 + 运行（nvJitLinkVersion，CPU）——安装态布局直连。
#   B) 消费方真实载体（cuda-samples 12.9 树 jitLto 样例 CMakeLists——上游原样，
#      含 find_library(NVJITLINK_LIB NAME nvJitLink PATHS ...)）：
#      -DCMAKE_LIBRARY_PATH=<shim lib> 注入 → configure（find_library 命中断言=
#      链接命令含 shim 路径）→ build（预期：编译过；链接止步 nvrtcGetLTOIR/
#      GetLTOIRSize undefined——LTO 死路输入生成端，nvJitLink 符号全解析；
#      与 GAPS #24 jitLto「部分支持/LTO 死路」口径一致）。
# 环境变量：SHIM_INSTALL_PREFIX、CS_129_TREE（默认 ~/cs-mars/12.9）、
#   CS_MARS_ENV（默认 ~/cs-mars/env.sh，cu-bridge 环境）、CUDAT_DIR（CUDAToolkit 根）。
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROBE_DIR="$(dirname "$HERE")"
REPO_ROOT="$(dirname "$(dirname "$PROBE_DIR")")"
OUT="${PROBE_WORK:-$PROBE_DIR/work}"
PREFIX="${SHIM_INSTALL_PREFIX:-$OUT/shim-install}"
EV="$PROBE_DIR/evidence"
TS=$(date -u +%Y%m%d-%H%M%S)
LOG=$EV/findlibrary_cmake-$TS.log
CS_129_TREE="${CS_129_TREE:-$HOME/cs-mars/12.9}"
CS_MARS_ENV="${CS_MARS_ENV:-$HOME/cs-mars/env.sh}"
CUDAT_DIR="${CUDAT_DIR:-/home/test/cu-bridge/CUDA_DIR}"
mkdir -p "$EV" "$OUT"

# shim 在位守卫：缺失时先自动跑 D-1（幂等安装）
if [ ! -f "$PREFIX/lib/libnvJitLink.so" ]; then
  echo "(shim 未安装——先跑 D-1)"
  bash "$HERE/probe_d_install_shim.sh" >/dev/null 2>&1 || true
fi

# cmake 解析（PATH 优先；离线机常见 venv 兜底）
CMAKE_BIN="${CMAKE:-}"
if [ -z "$CMAKE_BIN" ]; then
  if command -v cmake >/dev/null 2>&1; then
    CMAKE_BIN=cmake
  else
    for c in "$HOME/fa-venv/bin/cmake" "$HOME"/venv-*/bin/cmake; do
      [ -x "$c" ] && { CMAKE_BIN="$c"; break; }
    done
  fi
fi
if [ -z "$CMAKE_BIN" ]; then
  echo "FAIL: cmake 未定位（env CMAKE 或 PATH 或 venv 兜底）" | tee "$LOG"
  exit 1
fi

{
echo "== 探针 D-2：cmake find_library 集成验证（$TS）=="
echo "shim prefix: $PREFIX"
echo "cmake: $CMAKE_BIN ($($CMAKE_BIN --version 2>/dev/null | head -1))"

# ---------- 载体 A：最小 find_library 载体 ----------
echo; echo "--- [A] 最小载体（find_path + find_library，-DCMAKE_PREFIX_PATH）---"
rm -rf "$OUT/findlib_build"
if "$CMAKE_BIN" -S "$PROBE_DIR/src/cmake_findlib" -B "$OUT/findlib_build" \
     -DCMAKE_PREFIX_PATH="$PREFIX" -DCMAKE_BUILD_TYPE=Release 2>&1 | tail -8; then
  if "$CMAKE_BIN" --build "$OUT/findlib_build" 2>&1 | tail -4; then
    echo "--- 运行（CPU）---"
    "$OUT/findlib_build/findlib_probe" && echo "A-RESULT: PASS（find_library 命中 + 编译链接运行闭环）" \
      || echo "A-RESULT: FAIL（运行非零）"
  else
    echo "A-RESULT: FAIL（构建失败）"
  fi
else
  echo "A-RESULT: FAIL（configure 失败——find_path/find_library MISS）"
fi

# ---------- 载体 B：12.9 树 jitLto 真实载体 ----------
echo; echo "--- [B] cuda-samples 12.9 jitLto 载体（上游 CMakeLists 原样）---"
if [ ! -f "$CS_129_TREE/Samples/4_CUDA_Libraries/jitLto/CMakeLists.txt" ]; then
  echo "B-SKIP: jitLto CMakeLists 不在位（$CS_129_TREE）"
else
  # set -u 稳健：消费树 env.sh 引用 LD_LIBRARY_PATH 等可未设变量——先兜底
  export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:-}"
  # shellcheck disable=SC1090
  source "$CS_MARS_ENV" 2>/dev/null || true
  rm -rf "$OUT/jitlto_build"
  echo "configure（-DCMAKE_LIBRARY_PATH=$PREFIX/lib -DCUDAToolkit_ROOT=$CUDAT_DIR）..."
  "$CMAKE_BIN" -S "$CS_129_TREE/Samples/4_CUDA_Libraries/jitLto" -B "$OUT/jitlto_build" \
    -DCMAKE_LIBRARY_PATH="$PREFIX/lib" -DCUDAToolkit_ROOT="$CUDAT_DIR" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_CXX_FLAGS="-I$PREFIX/include -I/opt/hpcc/include/hcr -I/opt/hpcc/include" \
    > "$OUT/jitlto_configure.log" 2>&1
  CFG_RC=$?
  tail -6 "$OUT/jitlto_configure.log"
  echo "configure rc=$CFG_RC"
  # find_library 命中断言：链接命令含 shim 路径
  LINKFILE=$(find "$OUT/jitlto_build" -name "link.txt" -path "*jitLto*" 2>/dev/null | head -1)
  if [ -n "$LINKFILE" ] && grep -q "libnvJitLink" "$LINKFILE" 2>/dev/null; then
    echo "find_library 命中断言: PASS（链接命令含 shim：$(grep -o '[^ ]*libnvJitLink[^ ]*' "$LINKFILE" | head -1)）"
  else
  echo "find_library 命中断言: FAIL（链接命令未含 shim——检查 CMAKE_LIBRARY_PATH 注入）"
  fi
  echo "build..."
  "$CMAKE_BIN" --build "$OUT/jitlto_build" > "$OUT/jitlto_build.log" 2>&1
  BLD_RC=$?
  tail -12 "$OUT/jitlto_build.log"
  echo "build rc=$BLD_RC"
  if [ "$BLD_RC" -ne 0 ]; then
    echo "--- 失败面定界（预期：止步 nvrtcGetLTOIR 面——LTO 死路输入生成端；nvJitLink 面零失败）---"
    UNDEF=$(grep -oE "undefined reference to .[A-Za-z_]+" "$OUT/jitlto_build.log" 2>/dev/null | sort -u)
    echo "$UNDEF"
    NVJIT_UNDEF=$(printf '%s' "$UNDEF" | grep -c "nvJitLink" || true)
    NVRTC_LTO_UNDEF=$(printf '%s' "$UNDEF" | grep -cE "nvrtcGetLTOIR" || true)
    # 编译级形态：平台 nvrtc.h（桥 11.6 代际）无 nvrtcGetLTOIR 声明——
    # 死路输入生成端在声明级即止步（早于链接 undefined）
    NVRTC_LTO_NODECL=$(grep -cE "nvrtcGetLTOIR.*not declared" "$OUT/jitlto_build.log" 2>/dev/null || true)
    NVJIT_COMPILE_ERR=$(grep -cE "nvJitLink.*error|error.*nvJitLink" "$OUT/jitlto_build.log" 2>/dev/null || true)
    echo "nvJitLink* undefined 数: ${NVJIT_UNDEF:-0}（预期 0——shim 全解析）"
    echo "nvrtcGetLTOIR* undefined 数: ${NVRTC_LTO_UNDEF:-0}（链接级形态）"
    echo "nvrtcGetLTOIR not-declared 数: ${NVRTC_LTO_NODECL:-0}（编译级形态——桥 nvrtc.h 无声明）"
    echo "nvJitLink* 编译错误数: ${NVJIT_COMPILE_ERR:-0}（预期 0——统一声明头解析无碍）"
    if [ "${NVJIT_UNDEF:-1}" -eq 0 ] && [ "${NVJIT_COMPILE_ERR:-0}" -eq 0 ] \
       && { [ "${NVRTC_LTO_UNDEF:-0}" -ge 1 ] || [ "${NVRTC_LTO_NODECL:-0}" -ge 1 ]; }; then
      echo "B-RESULT: PASS（nvJitLink 面全解析；止步 LTO 死路输入生成端（nvrtcGetLTOIR 声明/符号缺）——口径与 GAPS #24 一致）"
    else
      echo "B-RESULT: 需人工判读（失败面与预期口径不符）"
    fi
  else
    echo "B-RESULT: 构建通过（超出预期口径——记录并复核 nvrtc LTOIR 面）"
  fi
fi

echo "== done: $LOG =="
} 2>&1 | tee "$LOG"
