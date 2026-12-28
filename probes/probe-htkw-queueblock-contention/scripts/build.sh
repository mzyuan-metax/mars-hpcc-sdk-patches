#!/usr/bin/env bash
# build.sh — 探针编译（真机执行；host-only，无设备代码）
# 用法：bash build.sh [输出目录，默认 ./bin]
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:-$HERE/bin}"
mkdir -p "$OUT"

HPCC="${HPCC_PATH:-/opt/hpcc}"
INC="$HPCC/include"
LIB="$HPCC/lib64"

# 限核降优先级（共享真机纪律）
CC="${CC:-taskset -c 0-3 nice -n 10 gcc}"

echo "== build holder/churn (hc_runtime C API) =="
for src in holder churn; do
    $CC -O2 -Wall -Wextra -o "$OUT/$src" "$HERE/src/$src.c" \
        -I"$INC" -I"$INC/hcr" -L"$LIB" -lhcruntime -ldl -Wl,-rpath,"$LIB"
    echo "  built $OUT/$src"
done

echo "== build handle_probe (htkw 直连，dlopen) =="
$CC -O2 -Wall -Wextra -o "$OUT/handle_probe" "$HERE/src/handle_probe.c" \
    -I"$INC" -ldl -Wl,-rpath,"$LIB"
echo "  built $OUT/handle_probe"

echo "== versions =="
sha256sum "$LIB/libhtc-runtime64.so.1.3.0" "$LIB/libhtkw.so.1.0.6" 2>/dev/null || true
"$HPCC/bin/htcc --version" 2>/dev/null | head -2 || true
echo "build ok -> $OUT"
