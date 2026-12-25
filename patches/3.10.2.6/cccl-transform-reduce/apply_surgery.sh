#!/bin/bash
# cuco 手术包——手术树物化脚本
# 用法：./apply_surgery.sh <cuco-src 路径@9f69f1f> <输出树目录>
# 在 cuco-src 副本上应用全部手术（__config 全量替换 + TransformReduce patch），
# 输出自包含手术树（不改动 cuco-src 原件）。
set -euo pipefail
SRC="${1:?usage: apply_surgery.sh <cuco-src> <out-tree>}"
OUT="${2:?usage: apply_surgery.sh <cuco-src> <out-tree>}"
HERE="$(cd "$(dirname "$0")" && pwd)"

[ -f "$SRC/include/cuco/detail/__config" ] || { echo "FATAL: $SRC 不是 cuco 源码树"; exit 1; }

rm -rf "$OUT"
mkdir -p "$OUT"
cp -r "$SRC"/. "$OUT"/

# ---- P1：detail/__config 全量替换（三硬门旁路 + barrier 门控关 + graph_spike_ext 引入）----
cp "$HERE/patches/cuco-detail___config" "$OUT/include/cuco/detail/__config"

# ---- P2：TransformReduce 手术（open_addressing_impl.cuh size() 2 调用点）----
patch -p1 -d "$OUT" < "$HERE/patches/0002-open_addressing_impl-TransformReduce.patch"

# ---- 物化自检 ----
grep -q "CUGRAPH-M1-SURGERY-1" "$OUT/include/cuco/detail/open_addressing/open_addressing_impl.cuh" \
  || { echo "FATAL: P2 手术未生效"; exit 1; }
grep -q "GRAPH-SPIKE-5" "$OUT/include/cuco/detail/__config" \
  || { echo "FATAL: P1 未生效"; exit 1; }
# 残留检查：排除注释行（手术注释中引用了上游签名原文）
if grep -vE '^\s*(//|\*|/\*)' "$OUT/include/cuco/detail/open_addressing/open_addressing_impl.cuh" \
   | grep -q "TransformReduce"; then
  echo "FATAL: TransformReduce 调用残留（非注释行）"; exit 1
fi

echo "surgery tree ready: $OUT"