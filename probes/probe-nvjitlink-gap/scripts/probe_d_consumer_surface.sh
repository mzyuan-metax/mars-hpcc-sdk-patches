#!/usr/bin/env bash
# probe_d_consumer_surface.sh — 探针 D-3：消费方级选项面/错误码矩阵（CPU 段）
#
# 消费形态 = 安装态（include/nvJitLink.h 统一声明面 + lib/libnvJitLink.so，
# -lnvJitLink 链接）；运行面 = src/consumer_surface.c 矩阵（选项接受/拒绝、
# 错误码语义化、门控、零输入 Complete、日志面）。
# 注：Create 需设备语境（TargetFromContext）——真机跑（GPU 在位即可，无需空闲；
# 无 GPU 会话机上 Create 失败属环境约束，非 shim 缺陷——如实记录）。
# 环境变量：SHIM_INSTALL_PREFIX、PROBE_WORK、BUILD_CPU。
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROBE_DIR="$(dirname "$HERE")"
OUT="${PROBE_WORK:-$PROBE_DIR/work}"
PREFIX="${SHIM_INSTALL_PREFIX:-$OUT/shim-install}"
EV="$PROBE_DIR/evidence"
TS=$(date -u +%Y%m%d-%H%M%S)
LOG=$EV/consumer_surface-$TS.log
CPU="${BUILD_CPU:-taskset -c 0-3 nice -n 10}"
mkdir -p "$EV" "$OUT"

# shim 在位守卫：缺失时先自动跑 D-1（幂等安装）
if [ ! -f "$PREFIX/lib/libnvJitLink.so" ]; then
  echo "(shim 未安装——先跑 D-1)"
  bash "$HERE/probe_d_install_shim.sh" >/dev/null 2>&1 || true
fi

{
echo "== 探针 D-3：消费方级 nvJitLink 面矩阵（$TS）=="
echo "prefix: $PREFIX"

echo "--- 构建（安装态消费：-I<prefix>/include -L<prefix>/lib -lnvJitLink）---"
$CPU gcc -O2 -Wall -I"$PREFIX/include" "$PROBE_DIR/src/consumer_surface.c" \
  -o "$OUT/consumer_surface" -L"$PREFIX/lib" -lnvJitLink \
  -Wl,-rpath,"$PREFIX/lib"
RC=$?
echo "build rc=$RC"
if [ "$RC" -ne 0 ]; then
  echo "RESULT: FAIL（构建失败——安装态消费面不通）"
  echo "== done: $LOG =="
  exit 0
fi

echo "--- 运行（CPU 段；设备语境=真机 GPU 在位）---"
$CPU "$OUT/consumer_surface"
RUN_RC=$?
echo
if [ "$RUN_RC" -eq 0 ]; then
  echo "RESULT: PASS（消费方级选项面/错误码矩阵全过）"
else
  echo "RESULT: FAIL（rc=$RUN_RC——逐行 FAIL 项见上；若全为 Create 系失败=无设备语境环境约束）"
fi
echo "== done: $LOG =="
} 2>&1 | tee "$LOG"
