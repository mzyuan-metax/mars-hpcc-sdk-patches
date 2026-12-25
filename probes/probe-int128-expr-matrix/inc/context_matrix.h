/* context_matrix.h —— htcc __int128 表达式上下文定界矩阵
 *
 * 缺口背景（GAPS.md #7）：htcc 设备端 __int128「类型上下文 OK / 表达式拒」——
 * 含 int128 的运算/转换表达式（含迭代器 difference_type 推导链）编译失败。
 * 跨项目 2/2（cuml W-C1 iota-diff + cudf P11b/P12）。
 *
 * 本探针逐格定界：类型声明 vs 运算 vs static_cast vs 迭代器差值推导。
 */
#pragma once
#include <cstddef>
#include <type_traits>

/* 执行空间宏门控：host-only 编译（g++ / htcc host 路径）下展开为空 */
#ifndef __CUDACC__
  #define __host__
  #define __device__
#endif

/* [格 1] 类型上下文：仅声明/别名，不参与运算 */
using probe_int128_t = __int128;
using probe_uint128_t = unsigned __int128;
template <typename T> struct probe_type_only { using type = T; };

/* [格 2] 运算上下文：加减乘除（host 侧，设备侧另行定界） */
__host__ __device__ inline probe_int128_t probe_arith(probe_int128_t a, probe_int128_t b) {
    return a + b;
}

/* [格 3] 转换上下文：static_cast int128 <-> 整型 */
__host__ __device__ inline long probe_cast_down(probe_int128_t v) {
    return static_cast<long>(v);
}
__host__ __device__ inline probe_int128_t probe_cast_up(long v) {
    return static_cast<probe_int128_t>(v);
}

/* [格 4] 迭代器差值推导链（cuml iota-diff 墙的同构最小形） */
template <typename Iter>
using probe_difference_type = typename Iter::difference_type;

/* 模拟 counting_iterator 的最小差值类型（CCCL __get_wider_signed 路径） */
struct probe_counting_iter {
    using difference_type = probe_int128_t;   /* int128 差值（缺口触发点） */
    long operator*() const { return 0; }
};

/* [格 5] 模板实例化上下文（cuml W-C1 确切触发形态）：
 * int128 差值经模板函数实例化 + static_cast 到 size_type——
 * W-C1 墙在 hc_cub::for_each 的 static_cast<size_type>(thrust::distance(...))，
 * 裸表达式 OK 但模板实例化路径拒（格 2/3/4 未覆盖此路径）。 */
/* 最小 distance（thrust::distance 同构：返回 difference_type） */
template <typename Iter>
__host__ __device__ inline typename Iter::difference_type probe_distance(Iter, Iter) {
    return typename Iter::difference_type{0};
}

template <typename Iter, typename SizeT>
__host__ __device__ inline SizeT probe_template_cast_distance(Iter first, Iter last) {
    auto d = probe_distance(first, last);         /* int128 差值 */
    return static_cast<SizeT>(d);                /* → size_type：W-C1 触发格 */
}

/* 模拟 for_each 消费链的最小实例化点 */
template <typename Iter>
__host__ __device__ inline long probe_for_each_like_distance(Iter first, Iter last) {
    return probe_template_cast_distance<Iter, long>(first, last);
}
