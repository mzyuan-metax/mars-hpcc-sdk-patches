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
