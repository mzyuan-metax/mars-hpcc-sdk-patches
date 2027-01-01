#!/usr/bin/env bash
# build_shim.sh — libnvJitLink.so shim 独立构建（补丁族 nvjitlink-shim）
#
# 定位：独立手动构建通道（探针/开发迭代用）——生产应用路径 = apply_shim.sh
#       （构建 + 安装态落位 + MARS-PATCH-NVJITLINK-SHIM marker 幂等，
#       .run 安装机制经 install.sh 钩子自动消费；见族 README「安装接线」节）。
# 产物：libnvJitLink.so（SONAME=libnvJitLink.so，直链 libhcruntime 原生面）。
# 幂等：重复构建覆盖产物（构建本身无副作用）；安装侧 marker 防重入设计见
#       族 README「应用方法与幂等 marker」节（MARS-PATCH-NVJITLINK-SHIM）。
# 环境变量：HPCC（SDK 根，默认 /opt/hpcc）、OUT（产物目录，默认 ./work）、
#           BUILD_CPU（限核前缀，可选，如 "taskset -c 0-3 nice -n 10"）。
set -eu
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$HERE/src"
HPCC="${HPCC:-/opt/hpcc}"
OUT="${OUT:-$HERE/work}"
CPU="${BUILD_CPU:-}"
mkdir -p "$OUT"

$CPU gcc -shared -fPIC -O2 -Wall -I"$HPCC/include" -I"$SRC" \
  "$SRC/nvjitlink_shim.c" -o "$OUT/libnvJitLink.so" \
  -L"$HPCC/lib" -lhcruntime \
  -Wl,-soname,libnvJitLink.so -Wl,-rpath,"$HPCC/lib"

nm -D --defined-only "$OUT/libnvJitLink.so" | grep -E ' T nvJitLink' | sort
echo "SONAME: $(objdump -p "$OUT/libnvJitLink.so" | grep SONAME)"
echo "NEEDED: $(readelf -d "$OUT/libnvJitLink.so" | grep NEEDED | tr '\n' ' ')"
echo "== build done: $OUT/libnvJitLink.so =="
