#!/usr/bin/env bash
# build.sh — 无设备 segfault 探针编译（真机执行）
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
mkdir -p "$HERE/bin"
HPCC="${HPCC_PATH:-/opt/hpcc}"
taskset -c 0-3 nice -n 10 g++ -O2 -Wall -Wextra -o "$HERE/bin/hctlassex_no_device" \
    "$HERE/src/hctlassex_no_device.cpp" \
    -I"$HPCC/include" -I"$HPCC/include/hcr" -L"$HPCC/lib64" -lhctlassEx -ldl -Wl,-rpath,"$HPCC/lib64"
echo "build ok -> $HERE/bin/hctlassex_no_device"
