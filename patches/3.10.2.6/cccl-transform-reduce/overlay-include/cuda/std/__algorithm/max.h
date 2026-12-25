// GRAPH-SPIKE VENDORED minimal stand-in（同 min.h；cuco 使用面 cuda::std::max 两参重载）
#ifndef _CUDA_STD___ALGORITHM_MAX_H_GRAPH_SPIKE
#define _CUDA_STD___ALGORITHM_MAX_H_GRAPH_SPIKE

namespace cuda {
namespace std {

template <class _Tp>
__host__ __device__ constexpr _Tp const &max(_Tp const &__a, _Tp const &__b) {
  return (__a < __b) ? __b : __a;
}

}  // namespace std
}  // namespace cuda

#endif  // _CUDA_STD___ALGORITHM_MAX_H_GRAPH_SPIKE
