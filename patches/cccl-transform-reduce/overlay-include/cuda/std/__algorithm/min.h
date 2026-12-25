// GRAPH-SPIKE VENDORED minimal stand-in（非上游 CCCL 实现）
// 背景：cuco 26.12 钉版（9f69f1f）include <cuda/std/__algorithm/min.h>（CCCL 3.x 内部头），
// fa-cudir libcu++ 树（2.8.2 代际）无此头。cuco 实际使用面仅 cuda::std::min 两参重载
// （bitwise_compare.cuh:75 / pair/helpers.cuh:75，均 min(std::size_t{16}, alignment)）。
// 此处提供语义等价最小实现（constexpr、host+device）。正式移植应 vendor 真 CCCL 实现或上游化。
#ifndef _CUDA_STD___ALGORITHM_MIN_H_GRAPH_SPIKE
#define _CUDA_STD___ALGORITHM_MIN_H_GRAPH_SPIKE

namespace cuda {
namespace std {

template <class _Tp>
__host__ __device__ constexpr _Tp const &min(_Tp const &__a, _Tp const &__b) {
  return (__b < __a) ? __b : __a;
}

}  // namespace std
}  // namespace cuda

#endif  // _CUDA_STD___ALGORITHM_MIN_H_GRAPH_SPIKE
