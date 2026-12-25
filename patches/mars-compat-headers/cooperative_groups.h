// cooperative_groups.h — Mars HTHPCC port shadow (P58).
//
// The SDK cooperative_groups header lacks cg::invoke_one / cg::invoke_one_broadcast
// (newer CUDA cooperative_groups API). cudf uses them in join/mark_join.cu and
// io/parquet/{decode_preprocess,page_hdr}.cu.
//
// Equivalents (block/warp group semantics):
//   invoke_one(group, f)          -- runs f on exactly one group thread
//                                    (thread_rank 0; side-effect-only usage in cudf).
//   invoke_one_broadcast(group, f)-- runs f on one thread, broadcasts the result
//                                    to all group threads (cg::broadcast).
//
// Lives in mars-compat (-I, first in search order) so ONLY <cooperative_groups.h>
// is shadowed; include_next pulls the real SDK header, then the two helpers are
// added to namespace cooperative_groups.
#pragma once

#include_next <cooperative_groups.h>

namespace cooperative_groups {

/// Runs `f` on exactly one thread of `group` (thread 0). Side-effect only.
template <typename Group, typename F>
inline void invoke_one(Group const& group, F f)
{
  if (group.thread_rank() == 0) { f(); }
}

/// Runs `f` on one thread of `group` and broadcasts its result to all threads.
template <typename Group, typename F>
inline auto invoke_one_broadcast(Group const& group, F f)
{
  using _T = decltype(f());
  _T result{};
  if (group.thread_rank() == 0) { result = f(); }
  return broadcast(group, result);
}

}  // namespace cooperative_groups