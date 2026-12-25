/* device_find.cuh — Mars HTHPCC port shim for cub::DeviceFind.
 *
 * hcCUB (/opt/hpcc/include/cub) has no device_find (vendor API generation gap,
 * confirmed by workspace audit). Required by:
 *   - CCCL 3.6 cuda/std/__pstl/cuda/find_if.h (pulled in via cuda/std/execution)
 *   - cudf cpp/src/dictionary/search.cu (cub::DeviceFind::FindIf)
 *
 * API implemented (matches CUB 2.x DeviceFind::FindIf):
 *   FindIf(d_temp_storage, temp_storage_bytes, d_in, d_output, pred, num_items, stream)
 * Semantics: *d_output = index of the first element satisfying pred, or num_items
 * if none. Temp storage is unused (two small kernels: init + grid-stride
 * atomicMin scan), so the sizing call reports 0 bytes.
 *
 * Both known call sites pass raw pointer outputs (int32 index); the kernels
 * therefore operate on int* internally (template parameters stay for API
 * compatibility — instantiation with pointer types compiles the reinterpret).
 *
 * This header lives in the mars-compat include directory, placed BEFORE
 * /opt/hpcc/include so it is found while real hcCUB headers keep precedence
 * for everything else.
 */
#pragma once

#include <cuda_runtime_api.h>

namespace cub {
namespace detail {
namespace mars_compat {

__global__ void __mars_find_init_kernel(int* d_output, size_t num_items)
{
  if (blockIdx.x == 0 && threadIdx.x == 0) {
    *d_output = static_cast<int>(num_items);
  }
}

template <typename InputIterator, typename Predicate>
__global__ void __mars_find_scan_kernel(
  InputIterator d_in, int* d_output, Predicate pred, size_t num_items)
{
  size_t i = blockIdx.x * blockDim.x + threadIdx.x;
  const size_t stride = gridDim.x * blockDim.x;
  for (; i < num_items; i += stride) {
    if (pred(d_in[i])) {
      atomicMin(d_output, static_cast<int>(i));
      return;  // atomicMin keeps the global first hit
    }
  }
}

}  // namespace mars_compat
}  // namespace detail

struct DeviceFind {
  //! Find the first index satisfying pred; *d_output = index or num_items.
  template <typename InputIterator, typename OutputIterator, typename Predicate>
  static cudaError_t FindIf(
    void* d_temp_storage,
    size_t& temp_storage_bytes,
    InputIterator d_in,
    OutputIterator d_output,
    Predicate pred,
    size_t num_items,
    cudaStream_t stream = 0)
  {
    temp_storage_bytes = 0;  // implementation needs no temporary storage
    if (num_items == 0) {
      return cudaSuccess;
    }
    if (d_temp_storage == nullptr) {
      return cudaSuccess;  // sizing call
    }
    int* out = reinterpret_cast<int*>(d_output);
    const int block = 256;
    const int grid = 1024;  // grid-stride covers any input size
    detail::mars_compat::__mars_find_init_kernel<<<1, 1, 0, stream>>>(out, static_cast<size_t>(num_items));
    detail::mars_compat::__mars_find_scan_kernel<<<grid, block, 0, stream>>>(
      d_in, out, pred, static_cast<size_t>(num_items));
    return cudaSuccess;
  }
};

}  // namespace cub