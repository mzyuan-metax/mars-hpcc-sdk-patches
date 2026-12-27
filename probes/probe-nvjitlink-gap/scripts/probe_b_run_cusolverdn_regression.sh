#!/bin/bash
# probe_b_run_cusolverdn_regression.sh — 探针 B-5：cuSolverDn_LinearSolver 回归（CPU 侧链接面）
#
# 口径：基线 make 树（Makefile 保留 -lnvJitLink 遗留标志）+ shim 在位
#       → make 链接通过即回归成功（run 段按台账口径豁免——已实证 build+run
#       双 pass；本回归只证「标志恢复 + shim 在位 → 链接过」）。
# 机制：EXTRA_LDFLAGS 注入 -L<shim 目录>（Makefile ALL_LDFLAGS 支持）；
#       cu-bridge 编译链（nvcc→cucc→htcc），env.sh 环境口径。
# 环境变量（必设）：
#   CS_MARS_TREE  cuSolverDn_LinearSolver 源码树路径（make 树，保留 -lnvJitLink 标志）
#   CS_MARS_ENV   该树环境脚本路径（env.sh，提供 cu-bridge 环境）
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROBE_DIR="$(dirname "$HERE")"
EV="$PROBE_DIR/evidence"
SHIM_LIB="${PROBE_WORK:-$PROBE_DIR/work}"
TS=$(date -u +%Y%m%d-%H%M%S)
LOG=$EV/cusolverdn_regression-$TS.log

TREE="${CS_MARS_TREE:-}"
if [ -z "$TREE" ] || [ ! -f "$TREE/Makefile" ]; then
  echo "SKIP: CS_MARS_TREE 未设置或无 Makefile（cuSolverDn 源码树不在本机）——回归跳过"
  exit 0
fi

{
echo "== cuSolverDn 回归（$TS）=="
echo "tree: $TREE"
grep -n 'nvJitLink' "$TREE/Makefile" | head -2

export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:-}"
[ -n "${CS_MARS_ENV:-}" ] && source "$CS_MARS_ENV"
export LD_LIBRARY_PATH="$SHIM_LIB:$LD_LIBRARY_PATH"

cd "$TREE"
# 清理旧产物（保留源码树纯净——build 产物在树内，回归后清理）
make clean >/dev/null 2>&1 || true

echo "--- make（EXTRA_LDFLAGS=-L$SHIM_LIB，taskset+nice 限核）---"
taskset -c 0-7 nice -n 10 timeout 600 make EXTRA_LDFLAGS="-L$SHIM_LIB" 2>&1 | tail -25
RC=$?
echo "make rc=$RC"

if [ $RC -eq 0 ] && [ -x ./cuSolverDn_LinearSolver ]; then
  echo "REGRESSION: PASS（-lnvJitLink 标志在位 + shim 在位 → 链接通过）"
  echo "--- 产物核验 ---"
  file ./cuSolverDn_LinearSolver
  ldd ./cuSolverDn_LinearSolver 2>/dev/null | grep -E 'nvJitLink|not found' || true
  echo "--- NEEDED 核验（shim SONAME 解析）---"
  readelf -d ./cuSolverDn_LinearSolver 2>/dev/null | grep -E 'nvJitLink|NEEDED' | head -8
else
  echo "REGRESSION: FAIL（rc=$RC）"
fi

# 树内产物清理（不污染源码树；日志已存档）
make clean >/dev/null 2>&1 || true
echo "== done: $LOG =="
} 2>&1 | tee "$LOG"
