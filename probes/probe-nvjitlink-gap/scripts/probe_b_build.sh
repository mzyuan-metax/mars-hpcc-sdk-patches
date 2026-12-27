#!/bin/bash
# probe_b_build.sh — 探针 B 构建（限核；CPU-only）
#
# 构建对象：
#   1) libnvJitLink.so shim（源 = patches/nvjitlink-shim/src/，直链 libhcruntime，
#      SONAME=libnvJitLink.so）
#   2) 探针 B 源码族（本目录 ../src/：semantics_probe / ltoir_gate_test /
#      wnvrtc_dlto_probe / magic_probe / e2e_minimal）
# 环境变量：HPCC（SDK 根，默认 /opt/hpcc）、PROBE_CPU（限核前缀，默认
#   "taskset -c 0-3 nice -n 10"）、SHIM_SRC（shim 源目录覆盖）。
set -eu
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROBE_DIR="$(dirname "$HERE")"
REPO_ROOT="$(dirname "$(dirname "$PROBE_DIR")")"
SRC="$PROBE_DIR/src"
SHIM_SRC="${SHIM_SRC:-$REPO_ROOT/patches/nvjitlink-shim/src}"
OUT="${PROBE_WORK:-$PROBE_DIR/work}"
HPCC="${HPCC:-/opt/hpcc}"
mkdir -p "$OUT"
CPU="${PROBE_CPU:-taskset -c 0-3 nice -n 10}"

echo "== [1/6] libnvJitLink.so shim（直链 libhcruntime，SONAME=libnvJitLink.so）=="
$CPU gcc -shared -fPIC -O2 -Wall -I"$HPCC/include" -I"$SHIM_SRC" \
  "$SHIM_SRC/nvjitlink_shim.c" -o "$OUT/libnvJitLink.so" \
  -L"$HPCC/lib" -lhcruntime \
  -Wl,-soname,libnvJitLink.so -Wl,-rpath,"$HPCC/lib"
nm -D --defined-only "$OUT/libnvJitLink.so" | grep -E ' T nvJitLink' | sort
echo "SONAME: $(objdump -p "$OUT/libnvJitLink.so" | grep SONAME)"
echo "NEEDED: $(readelf -d "$OUT/libnvJitLink.so" | grep NEEDED | tr '\n' ' ')"

echo "== [2/6] semantics_probe（复核清单 1–4，CPU）=="
$CPU gcc -O2 -Wall -I"$HPCC/include" -I"$SRC" "$SRC/semantics_probe.c" \
  -o "$OUT/semantics_probe" -L"$HPCC/lib" -lhcruntime -Wl,-rpath,"$HPCC/lib"

echo "== [3/6] ltoir_gate_test（LTOIR 负门控，CPU）=="
$CPU gcc -O2 -Wall -I"$SRC" -I"$SHIM_SRC" "$SRC/ltoir_gate_test.c" \
  -o "$OUT/ltoir_gate_test" -L"$OUT" -lnvJitLink -Wl,-rpath,"$OUT"

echo "== [4/6] wnvrtc_dlto_probe（-dlto 探测，CPU，dlopen）=="
$CPU gcc -O2 -Wall "$SRC/wnvrtc_dlto_probe.c" \
  -o "$OUT/wnvrtc_dlto_probe" -ldl

echo "== [5/6] magic_probe（bitcode 容器格式取证，CPU）=="
$CPU gcc -O2 -Wall -I"$HPCC/include" -I"$SRC" "$SRC/magic_probe.c" \
  -o "$OUT/magic_probe" -L"$HPCC/lib" -lhcruntime -Wl,-rpath,"$HPCC/lib"

echo "== [6/6] e2e_minimal（GPU 段用例，此处仅构建）=="
$CPU gcc -O2 -Wall -I"$HPCC/include" -I"$SRC" -I"$SHIM_SRC" "$SRC/e2e_minimal.c" \
  -o "$OUT/e2e_minimal" -L"$OUT" -lnvJitLink -L"$HPCC/lib" -lhcruntime \
  -Wl,-rpath,"$OUT" -Wl,-rpath,"$HPCC/lib" -lm

echo "== build done =="
ls -la "$OUT"
