#!/bin/bash
# build_matrix.sh —— htcc 内联汇编约束面逐格定界
# 判据：每格独立编译，记录 OK/REJECT —— 定界 htcc 支持的约束集合。
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/src/constraint_cells.cu"

HTCC="${HTCC:-}"
if [ -z "$HTCC" ]; then
  for c in htcc /opt/hpcc/htgpu_llvm/bin/htcc; do
    if command -v "$c" >/dev/null 2>&1 || [ -x "$c" ]; then HTCC="$c"; break; fi
  done
fi
if [ -z "$HTCC" ]; then echo "htcc 不可用——请在真机（HPCC SDK 环境）运行"; exit 1; fi

# 逐格：抽取单 kernel 编译（用 -D 选择不了，改用独立编译单元 + 函数隔离）
# 简化：整文件编译，若失败则逐格剥离（grep 错误行号定位格）
declare -a CELLS=("cell_r32|r32 32位整型" "cell_l64|l64 64位整型（预期缺口）" "cell_h32|h32 16位" "cell_f32|f32 浮点" "cell_d64|d64 64位浮点" "cell_ld64_ptr|l 约束指针")

echo "=== htcc 内联汇编约束矩阵（编译器：$HTCC）==="
echo "--- 整文件编译（含全部格）---"
if "$HTCC" -std=c++17 -c "$SRC" -o "$HERE/asm_all.o" 2>"$HERE/err_all.log"; then
  echo "  [OK] 全部约束格编译通过（htcc 约束面宽于预期——定界需修订）"
else
  echo "  [部分失败] 逐格剥离定位："
  for entry in "${CELLS[@]}"; do
    fn="${entry%%|*}"; desc="${entry##*|}"
    # 抽取单 kernel 到临时文件编译
    { echo '#include <cstdint>'; sed -n "/__global__ void $fn/,/^}/p" "$SRC"; } > "$HERE/cell_tmp.cu"
    if "$HTCC" -std=c++17 -c "$HERE/cell_tmp.cu" -o "$HERE/cell_tmp.o" 2>"$HERE/err_cell.log"; then
      echo "    [OK]     $desc"
    else
      reason=$(grep -m1 -iE "error|constraint|unsupported" "$HERE/err_cell.log" 2>/dev/null | head -1 | cut -c1-90)
      echo "    [REJECT] $desc ← ${reason:-编译失败}"
    fi
  done
fi
rm -f "$HERE/asm_all.o" "$HERE/err_all.log" "$HERE/cell_tmp.cu" "$HERE/cell_tmp.o" "$HERE/err_cell.log"
echo ""
echo "=== 完成。判读：l64 REJECT = 缺口复现（GAPS #6 成立）；全 OK = 缺口消失/定界修订 ==="
