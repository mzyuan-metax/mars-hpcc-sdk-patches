#!/bin/bash
# build_matrix.sh —— htcc __int128 表达式上下文逐格定界
# 判据：每格独立编译，记录 OK/REJECT —— 定界「类型上下文 OK / 表达式拒」的边界。
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
INC="$HERE/inc"
SRC="$HERE/src/matrix_test.cpp"

HTCC="${HTCC:-}"
if [ -z "$HTCC" ]; then
  for c in htcc /opt/hpcc/htgpu_llvm/bin/htcc; do
    if command -v "$c" >/dev/null 2>&1 || [ -x "$c" ]; then HTCC="$c"; break; fi
  done
fi
if [ -z "$HTCC" ]; then echo "htcc 不可用——请在真机（HPCC SDK 环境）运行"; exit 1; fi

declare -a CELLS=(
  "TEST_CELL_1_TYPE_ONLY|格1 类型上下文（声明/别名）"
  "TEST_CELL_2_ARITH|格2 运算（+）"
  "TEST_CELL_3_CAST|格3 static_cast 转换"
  "TEST_CELL_4_ITER_DIFF|格4 迭代器差值推导（类型层）"
  "TEST_CELL_5_TEMPLATE_INSTANTIATION|格5 模板实例化 + static_cast（W-C1 确切形态）"
)

echo "=== htcc __int128 表达式上下文矩阵（编译器：$HTCC）==="
for entry in "${CELLS[@]}"; do
  macro="${entry%%|*}"; desc="${entry##*|}"
  if "$HTCC" -std=c++17 -D"$macro" -I"$INC" "$SRC" -o "$HERE/cell_$macro" 2>"$HERE/err_$macro.log"; then
    echo "  [OK]     $desc"
  else
    reason=$(grep -m1 -iE "error|int128|__int128" "$HERE/err_$macro.log" 2>/dev/null | head -1 | cut -c1-90)
    echo "  [REJECT] $desc  ← ${reason:-编译失败}"
  fi
done
echo ""
echo "=== 对照：g++（基线，全格应 OK）==="
for entry in "${CELLS[@]}"; do
  macro="${entry%%|*}"
  if g++ -std=c++17 -D"$macro" -I"$INC" "$SRC" -o /dev/null 2>/dev/null; then
    echo "  [OK] $macro"
  else
    echo "  [FAIL] $macro（g++ 失败=探针自身问题）"
  fi
done
rm -f "$HERE"/cell_TEST_* "$HERE"/err_TEST_*.log
echo ""
echo "=== 完成。清理中间产物请删除 cell_* / err_* ==="

echo ""
echo "--- [设备路径格] device_cell.cu（htcc .cu 设备编译）---"
if [ -n "$HTCC" ]; then
  if "$HTCC" -std=c++17 -I"$INC" "$HERE/src/device_cell.cu" -o "$HERE/device_cell" 2>"$HERE/err_device.log"; then
    echo "  [OK] 设备路径 int128 运算/转换编译通过"
  else
    reason=$(grep -m1 -iE "error|int128" "$HERE/err_device.log" 2>/dev/null | head -1 | cut -c1-100)
    echo "  [REJECT] 设备路径 int128 被拒 ← ${reason:-编译失败}"
    echo "    （缺口定界：设备前端拒 int128——host 格全过对照）"
  fi
  rm -f "$HERE/device_cell" "$HERE/err_device.log"
else
  echo "  htcc 不可用，跳过设备路径格"
fi
