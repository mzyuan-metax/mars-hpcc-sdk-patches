#!/usr/bin/env bash
# apply_shim.sh — nvjitlink-shim 补丁族应用脚本（生产化形态）
#
# 职责：构建 libnvJitLink.so shim 并安装进补丁安装态布局（脱手 build_shim.sh
#       独立手动脚本形态——本脚本为 .run 安装机制与手动应用双通道消费入口）。
# 幂等：MARS-PATCH-NVJITLINK-SHIM marker 文件防重入（沿 MARS-PATCH-* 惯例，
#       cccl-iota-diff/patch_cccl_iota_diff.py 先例）——marker 在位且源指纹
#       一致 = 已应用，SKIP；源指纹变化（族升级）= 重建覆盖。
# 用法：apply_shim.sh [--prefix DIR] [--hpcc DIR] [--build-cpu "前缀"]
#   --prefix    安装根（默认 $HPCC_PATCHES_HOME 或 /opt/hpcc-patches）
#   --hpcc      SDK 根（默认 env HPCC → HPCC_SDK_DIR → /opt/hpcc 自动探测）
#   --build-cpu 限核前缀（可选，如 "taskset -c 0-3 nice -n 10"；CPU 密集纪律）
# 安装态落位（库放置路径规范，族 README「安装接线」节）：
#   <prefix>/lib/libnvJitLink.so     （SONAME=libnvJitLink.so，NEEDED=libhcruntime.so）
#   <prefix>/include/nvJitLink.h     （统一声明面；单一事实源 = ../mars-compat-headers/）
#   <prefix>/.MARS-PATCH-NVJITLINK-SHIM （marker：源指纹 + 时间戳 + SDK 路径）
set -eu

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$(dirname "$HERE")")"
SRC="$HERE/src"
UNIFIED_HEADER="$REPO_ROOT/patches/mars-compat-headers/nvJitLink.h"
MARKER_NAME=".MARS-PATCH-NVJITLINK-SHIM"

PREFIX="${HPCC_PATCHES_HOME:-/opt/hpcc-patches}"
HPCC="${HPCC:-${HPCC_SDK_DIR:-}}"
CPU="${BUILD_CPU:-}"

while [ $# -gt 0 ]; do
  case "$1" in
    --prefix)    PREFIX="$2"; shift 2 ;;
    --hpcc)      HPCC="$2"; shift 2 ;;
    --build-cpu) CPU="$2"; shift 2 ;;
    *) echo "FAIL: 未知参数 $1（用法见脚本头注）" >&2; exit 2 ;;
  esac
done

# SDK 根探测（preflight 同口径：find 自遍历，勿变量拼接路径 + [ -x ]）
if [ -z "$HPCC" ]; then
  for d in /opt/hpcc /opt/hpcc-*; do
    [ -d "$d" ] || continue
    hit=$(find -L "$d" -maxdepth 3 -name htcc -type f 2>/dev/null | head -1)
    if [ -n "$hit" ]; then HPCC="$d"; break; fi
  done
fi
[ -n "$HPCC" ] && [ -d "$HPCC" ] || {
  echo "FAIL: SDK 根未定位（--hpcc / env HPCC / HPCC_SDK_DIR 或 /opt/hpcc* 自动探测）" >&2
  exit 1
}
command -v gcc >/dev/null 2>&1 || { echo "FAIL: gcc 缺失（shim 构建必需）" >&2; exit 1; }
[ -f "$UNIFIED_HEADER" ] || { echo "FAIL: 统一声明头缺失 $UNIFIED_HEADER" >&2; exit 1; }

# 源指纹（幂等判据：实现 + 统一声明头）
FP=$(cat "$SRC/nvjitlink_shim.c" "$UNIFIED_HEADER" | sha256sum | cut -d' ' -f1)
MARKER="$PREFIX/$MARKER_NAME"
if [ -f "$MARKER" ] && grep -q "source_sha256=$FP" "$MARKER" 2>/dev/null; then
  echo "SKIP: $MARKER 在位且源指纹一致（$FP）——已应用，幂等跳过"
  exit 0
fi

echo "== nvjitlink-shim 应用（prefix=$PREFIX / sdk=$HPCC）=="
mkdir -p "$PREFIX/lib" "$PREFIX/include"

# 1) 构建 libnvJitLink.so（独立 .so 文件形态——Boss 已确认；直链原生链接面）
$CPU gcc -shared -fPIC -O2 -Wall -I"$HPCC/include" -I"$SRC" -I"$REPO_ROOT/patches/mars-compat-headers" \
  "$SRC/nvjitlink_shim.c" -o "$PREFIX/lib/libnvJitLink.so" \
  -L"$HPCC/lib" -lhcruntime \
  -Wl,-soname,libnvJitLink.so -Wl,-rpath,"$HPCC/lib"

# 2) 安装统一声明头（与 shim 配套；桩头单一事实源镜像）
cp "$UNIFIED_HEADER" "$PREFIX/include/nvJitLink.h"

# 3) marker（源指纹 + 元数据；卸载按 manifest/目录纯净清除，marker 随 $PREFIX 删除）
{
  echo "family=nvjitlink-shim"
  echo "marker=MARS-PATCH-NVJITLINK-SHIM"
  echo "source_sha256=$FP"
  echo "sdk_root=$HPCC"
  echo "applied_at=$(date -u +%FT%TZ)"
} > "$MARKER"

# 4) 核验（符号面 / SONAME / NEEDED）
echo "-- 核验 --"
NSYM=$(nm -D --defined-only "$PREFIX/lib/libnvJitLink.so" | grep -cE ' T nvJitLink' || true)
echo "nvJitLink* 导出符号数: $NSYM"
echo "SONAME: $(objdump -p "$PREFIX/lib/libnvJitLink.so" | grep SONAME | tr -s ' ')"
echo "NEEDED: $(readelf -d "$PREFIX/lib/libnvJitLink.so" | grep NEEDED | tr '\n' ' ')"
[ "$NSYM" -ge 17 ] || { echo "FAIL: 符号面不足 17（实际 $NSYM）" >&2; exit 1; }
echo "APPLIED: $PREFIX/lib/libnvJitLink.so + $PREFIX/include/nvJitLink.h（marker: $MARKER）"