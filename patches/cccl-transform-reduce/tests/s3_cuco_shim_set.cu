// Spike 2 S3 — cuco static_set 端到端（cugraph key_store 同款实例化，allocator 以 cuco 默认替代 rmm）
// 实例化面逐参数对齐 cugraph/cpp/include/cugraph/prims/key_store.cuh：
//   static_set<int32_t, extent<size_t>, thread_scope_device, equal_to,
//              linear_probing<1, cuda::hash<int32_t, murmurhash3_32>>, <alloc>, storage<1>>
// 覆盖：device_ref 并发 insert + contains 正/负例。
// 编译（真机）：nvcc -std=c++17 -Iadapt-include -I$CUCO/include -I$HPCC_PATH/include s3_cuco_shim_set.cu -o s3
#include <cuco/static_set.cuh>
#include <thrust/device_vector.h>
#include <thrust/sequence.h>
#include <cstdio>

constexpr int N = 4096;

using Set = cuco::static_set<int32_t,
                             cuco::extent<std::size_t>,
                             cuda::thread_scope_device,
                             cuda::std::equal_to<int32_t>,
                             cuco::linear_probing<1, cuda::hash<int32_t, cuda::hash_algorithm::murmurhash3_32>>,
                             cuco::cuda_allocator<int32_t>,  // 替代 rmm::mr::polymorphic_allocator（W1a 前置）
                             cuco::storage<1>>;

template <typename SetRef>
__global__ void insert_kernel(SetRef ref, const int32_t *keys, int n, int *n_inserted) {
  int tid = blockIdx.x * blockDim.x + threadIdx.x;
  if (tid < n) {
    if (ref.insert(keys[tid])) atomicAdd(n_inserted, 1);
  }
}

template <typename SetRef>
__global__ void contains_kernel(SetRef ref, const int32_t *keys, int n,
                                int *n_contains, int *n_not_contains) {
  int tid = blockIdx.x * blockDim.x + threadIdx.x;
  if (tid < n) {
    if (ref.contains(keys[tid])) {
      atomicAdd(n_contains, 1);
    } else {
      atomicAdd(n_not_contains, 1);
    }
  }
}

#define CK(x)                                                                        \
  do {                                                                              \
    cudaError_t e_ = (x);                                                            \
    if (e_ != cudaSuccess) {                                                         \
      printf("S3 CUDA err: %s @line %d\n", cudaGetErrorString(e_), __LINE__);        \
      return 1;                                                                      \
    }                                                                                \
  } while (0)

int main() {
  std::size_t const capacity = 2 * static_cast<std::size_t>(N);

  // ctor#1: (capacity, empty_key, pred, probing, scope={}, storage={}, alloc={}, stream={})
  Set set{capacity,
          cuco::empty_key{-1},
          cuda::std::equal_to<int32_t>{},
          cuco::linear_probing<1, cuda::hash<int32_t, cuda::hash_algorithm::murmurhash3_32>>{}};

  thrust::device_vector<int32_t> keys(N);
  thrust::sequence(keys.begin(), keys.end(), 0);

  int *d_counters = nullptr;  // [0]=n_inserted [1]=n_contains [2]=n_not_contains(负例段)
  CK(cudaMalloc(reinterpret_cast<void **>(&d_counters), 3 * sizeof(int)));
  CK(cudaMemset(d_counters, 0, 3 * sizeof(int)));

  constexpr int block = 128;
  int grid = (N + block - 1) / block;

  auto insert_ref = set.ref(cuco::insert);
  insert_kernel<<<grid, block>>>(insert_ref, keys.data().get(), N, d_counters);
  CK(cudaGetLastError());
  CK(cudaDeviceSynchronize());

  auto contains_ref = set.ref(cuco::contains);
  // 正例：0..N-1 应全部 contains
  contains_kernel<<<grid, block>>>(contains_ref, keys.data().get(), N, d_counters + 1, d_counters + 2);
  CK(cudaGetLastError());
  CK(cudaDeviceSynchronize());

  // 负例：N..2N-1 未插入段——用 keys 向量外推（临时分配）
  thrust::device_vector<int32_t> miss_keys(N);
  thrust::sequence(miss_keys.begin(), miss_keys.end(), N);
  int *d_neg = nullptr;
  CK(cudaMalloc(reinterpret_cast<void **>(&d_neg), sizeof(int)));
  CK(cudaMemset(d_neg, 0, sizeof(int)));
  int *d_neg2 = nullptr;
  CK(cudaMalloc(reinterpret_cast<void **>(&d_neg2), sizeof(int)));
  CK(cudaMemset(d_neg2, 0, sizeof(int)));
  contains_kernel<<<grid, block>>>(contains_ref, miss_keys.data().get(), N, d_neg, d_neg2);
  CK(cudaGetLastError());
  CK(cudaDeviceSynchronize());

  int h[3], hn[2];
  CK(cudaMemcpy(h, d_counters, sizeof(h), cudaMemcpyDeviceToHost));
  // d_neg/d_neg2 为两个独立 4 字节分配（负例 contains/not_contains 计数）——分开回读
  CK(cudaMemcpy(hn, d_neg, sizeof(int), cudaMemcpyDeviceToHost));
  CK(cudaMemcpy(hn + 1, d_neg2, sizeof(int), cudaMemcpyDeviceToHost));
  printf("S3 device_ref insert   : %d/%d [expect %d]\n", h[0], N, N);
  printf("S3 contains positive   : %d/%d [expect %d]\n", h[1], N, N);
  printf("S3 contains negative   : contained=%d not_contained=%d [expect 0 / %d]\n", hn[0], hn[1], N);

  bool ok = (h[0] == N) && (h[1] == N) && (hn[0] == 0) && (hn[1] == N);
  printf("%s\n", ok ? "S3-OK" : "S3-FAIL");
  cudaFree(d_counters);
  cudaFree(d_neg);
  cudaFree(d_neg2);
  return ok ? 0 : 1;
}
