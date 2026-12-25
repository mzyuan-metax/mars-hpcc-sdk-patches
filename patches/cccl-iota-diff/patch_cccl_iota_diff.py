#!/usr/bin/env python3
"""patch_cccl_iota_diff.py — staged CCCL int128 墙补丁（cuml-mars 墙补丁族新增）。

墙定界（2026-12-24 真机实证，cuml build run1）：
  htcc __int128 = 类型上下文 OK / **表达式拒**（工具链缺口速查在案）。
  CCCL `cuda::__get_wider_signed<_Tp>`（cuda/__fwd/iterator.h）在
  `_CCCL_HAS_INT128()` 为真且 sizeof(_Tp) >= 8 时返回 `__int128_t`
  → `_IotaDiffT<unsigned long>` = __int128 →
  `counting_iterator<unsigned long>::difference_type` = __int128 →
  hc_cub::for_each（thrust/system/hc/detail/for_each.h:104）
  `static_cast<size_type>(thrust::distance(...))` 表达式上下文 int128 → 拒。
  消费链：cuml pca.cu/tsvd.cu → raft linalg/detail/svd.cuh:142 →
  raft matrix/reverse.cuh colReverse/rowReverse → thrust::for_each。
  raft 自身 cpp/src 零实例化（header-only 消费面）→ raft 构建未命中；
  cuml 为首个触发者。

修复：__get_wider_signed 的 int128 分支回落 `long long`（与非 int128 平台
  分支同构——counting iterator 差值类型 long long 语义充分；8 字节起点的
  差值不会超出 long long 范围）。单行替换，MARS-PATCH 标记幂等。

影响面：仅 __get_wider_signed（counting_iterator 差值推导专用）；
  _CCCL_HAS_INT128 全局语义不动（cstdint/simd/type_traits 族不受累）。
"""
import sys

path = sys.argv[1] if len(sys.argv) > 1 else "cuda/__fwd/iterator.h"
MARK = "MARS-PATCH-IOTA-DIFF"

src = open(path, encoding="utf-8").read()
if MARK in src:
    print(f"SKIP (already patched): {path}")
    sys.exit(0)

old = """  else // if constexpr (sizeof(_Start) < sizeof(__int128_t))
  {
    return ::cuda::std::type_identity<__int128_t>{};
  }
"""
new = """  else // if constexpr (sizeof(_Start) < sizeof(__int128_t))
  {
    // MARS-PATCH-IOTA-DIFF: htcc int128 表达式墙——回落 long long
    // （与非 int128 平台分支同构；counting iterator 差值语义充分）
    return ::cuda::std::type_identity<long long>{};
  }
"""
if old not in src:
    print(f"FATAL: anchor not found in {path}", file=sys.stderr)
    sys.exit(1)
src = src.replace(old, new, 1)
open(path, "w", encoding="utf-8").write(src)
print(f"PATCHED: {path}")