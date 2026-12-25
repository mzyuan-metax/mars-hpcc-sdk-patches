#!/bin/bash
# build_compare.sh —— visibility 传播缺口最小复现：同一源码 g++ vs htcc 编译，
# 对比动态符号表导出情况。
#
# 判据：
#   g++  （基线，传播正确）：probe_* 符号导出为 T（DEFAULT，可见）
#   htcc （预期缺口）      ：probe_* 符号隐藏/缺失（HIDDEN，下游不可见）
#
# 用法：bash build_compare.sh   （htcc 缺失时自动跳过 htcc 侧）
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
INC="$HERE/inc"
SRC="$HERE/src/lib_impl.cpp"

echo "=== 编译参数：-shared -fPIC -fvisibility=hidden（导出宏应覆盖为 DEFAULT）==="
echo ""

echo "--- [1/2] g++（基线：visibility 传播正确）---"
if g++ -shared -fPIC -fvisibility=hidden -I"$INC" "$SRC" -o "$HERE/lib_gcc.so" 2>"$HERE/build_gcc.err"; then
  n=$(nm -D "$HERE/lib_gcc.so" 2>/dev/null | grep -c "probe_exported")
  echo "  导出 probe_exported_* 符号数：$n"
  nm -D "$HERE/lib_gcc.so" 2>/dev/null | grep "probe_exported" | head -4 | sed 's/^/    /'
  [ "$n" -ge 2 ] && echo "  => g++ 基线符合预期（符号导出）" || echo "  => 意外：g++ 未导出（检查编译）"
else
  echo "  g++ 编译失败："; head -3 "$HERE/build_gcc.err" | sed 's/^/    /'
fi
echo ""

echo "--- [2/2] htcc（预期缺口：visibility 不传播）---"
HTCC="${HTCC:-}"
if [ -z "$HTCC" ]; then
  for c in htcc /opt/hpcc/htgpu_llvm/bin/htcc; do
    if command -v "$c" >/dev/null 2>&1 || [ -x "$c" ]; then HTCC="$c"; break; fi
  done
fi
if [ -n "$HTCC" ]; then
  if "$HTCC" -shared -fPIC -fvisibility=hidden -I"$INC" "$SRC" -o "$HERE/lib_htcc.so" 2>"$HERE/build_htcc.err"; then
    n=$(nm -D "$HERE/lib_htcc.so" 2>/dev/null | grep -c "probe_exported")
    echo "  导出 probe_exported_* 符号数：$n"
    nm -D "$HERE/lib_htcc.so" 2>/dev/null | grep "probe_exported" | head -4 | sed 's/^/    /'
    if [ "$n" -lt 2 ]; then
      echo "  => 缺口复现：htcc 未传播 visibility（符号隐藏，下游 cimport/跨 TU 将未定义）"
    else
      echo "  => 缺口消失：htcc 已正确传播 visibility（转支持候选——更新 GAPS.md #8）"
    fi
  else
    echo "  htcc 编译失败（记录为另一种定界）："; head -3 "$HERE/build_htcc.err" | sed 's/^/    /'
  fi
else
  echo "  htcc 不可用——请在真机（HPCC SDK 环境）运行本探针"
fi
echo ""
echo "=== 完成。清理中间产物请删除 lib_*.so / build_*.err ==="

echo ""
echo "--- [#8 CUDA 路径格] cuda_path_cell.cu（htcc .cu + hidden preset）---"
HTCC_C="${HTCC:-}"
if [ -z "$HTCC_C" ]; then
  for c in htcc /opt/hpcc/htgpu_llvm/bin/htcc; do
    if command -v "$c" >/dev/null 2>&1 || [ -x "$c" ]; then HTCC_C="$c"; break; fi
  done
fi
if [ -n "$HTCC_C" ]; then
  if "$HTCC_C" -std=c++17 -fvisibility=hidden -shared -fPIC "$HERE/src/cuda_path_cell.cu" -o "$HERE/lib_cuda.so" 2>"$HERE/err_cuda.log"; then
    n=$(nm -D "$HERE/lib_cuda.so" 2>/dev/null | grep -c "cuda_path_exported")
    if [ "$n" -ge 1 ]; then
      echo "  [OK] CUDA 路径导出符号可见（$n 个）——CUDA 路径亦正确传播"
    else
      echo "  [REJECT] CUDA 路径导出符号隐藏（P86 复现：htcc CUDA 路径不传播 visibility）"
    fi
  else
    echo "  [编译失败] CUDA 路径格（记录为定界）："; head -2 "$HERE/err_cuda.log" | sed 's/^/    /'
  fi
  rm -f "$HERE/lib_cuda.so" "$HERE/err_cuda.log"
else
  echo "  htcc 不可用，跳过 CUDA 路径格"
fi
