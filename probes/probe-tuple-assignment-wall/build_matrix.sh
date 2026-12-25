#!/bin/bash
# build_matrix.sh —— hcThrust tuple 代际墙逐格定界（htcc vs g++ 对照）
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/src/tuple_cells.cpp"
INC_SDK="/opt/hpcc/include"

HTCC="${HTCC:-}"
if [ -z "$HTCC" ]; then
  for c in htcc /opt/hpcc/htgpu_llvm/bin/htcc; do
    if command -v "$c" >/dev/null 2>&1 || [ -x "$c" ]; then HTCC="$c"; break; fi
  done
fi

declare -a CELLS=(
  "TEST_TUPLE_CELL_1_CONSTRUCT|格1 构造+成员访问（基线）"
  "TEST_TUPLE_CELL_2_OPERATOR_ASSIGN|格2 member operator=（赋值族）"
  "TEST_TUPLE_CELL_3_ZIP_ITERATOR|格3 zip_iterator 双输出（W-SORTZIP）"
  "TEST_TUPLE_CELL_4_ITERATOR_TRAITS|格4 iterator_traits"
)

run_compiler() {
  local name="$1"; shift
  local bin="$1"; shift
  echo "=== $name（$bin）==="
  if [ -z "$bin" ]; then echo "  编译器不可用，跳过"; return; fi
  for entry in "${CELLS[@]}"; do
    macro="${entry%%|*}"; desc="${entry##*|}"
    if "$bin" -std=c++17 -D"$macro" -I"$INC_SDK" "$SRC" -c -o "$HERE/cell.o" 2>"$HERE/err.log"; then
      echo "  [OK]     $desc"
    else
      reason=$(grep -m1 -iE "error" "$HERE/err.log" 2>/dev/null | head -1 | cut -c1-95)
      echo "  [REJECT] $desc ← ${reason:-编译失败}"
    fi
  done
  rm -f "$HERE/cell.o" "$HERE/err.log"
}

run_compiler "htcc（hcThrust 代际墙候选）" "$HTCC"
echo ""
run_compiler "g++（基线对照，SDK thrust 头）" "g++"
echo ""
echo "=== 判读：htcc REJECT 而 g++ OK 的格 = 代际墙触发点（GAPS #9 定界）==="

echo ""
echo "--- [W-GV 同构格] wgv_analog.cpp（值参 tuple vs zip-ref 转换）---"
if [ -n "$HTCC" ]; then
  if "$HTCC" -std=c++17 -I"$INC_SDK" "$HERE/src/wgv_analog.cpp" -c -o "$HERE/wgv.o" 2>"$HERE/err_wgv.log"; then
    echo "  [OK] htcc：zip-ref -> 值参 tuple 转换通过（W-GV 类不触发）"
  else
    reason=$(grep -m1 -iE "error|no known conversion|cannot" "$HERE/err_wgv.log" 2>/dev/null | head -1 | cut -c1-100)
    echo "  [REJECT] htcc：W-GV 类转换缺陷复现 ← ${reason:-编译失败}"
  fi
  rm -f "$HERE/wgv.o" "$HERE/err_wgv.log"
fi
if command -v g++ >/dev/null 2>&1; then
  if g++ -std=c++17 -I"$INC_SDK" "$HERE/src/wgv_analog.cpp" -c -o /dev/null 2>/dev/null; then
    echo "  [OK] g++：转换通过（基线）"
  else
    echo "  [REJECT] g++：转换失败（基线异常——SDK 头自身问题）"
  fi
fi
