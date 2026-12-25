// Spike 2 S2 — cuco static_map 端到端（shim cuda::hash + cugraph kv_store 同款 linear_probing<1>）
// 覆盖：device_ref 并发 insert（含 atomicAdd 计数）+ device_ref find/increment + host bulk find 对拍。
// 编译（真机）：nvcc -std=c++17 -Iadapt-include -I$CUCO/include -I$HPCC_PATH/include s2_cuco_shim_map.cu -o s2
#include <cuco/static_map.cuh>
#include <cuda/atomic>
#include <thrust/device_vector.h>
#include <thrust/equal.h>
#include <thrust/sequence.h>
#include <cstdio>

constexpr int N = 4096;  // 轻探针

template <typename MapRef>
__global__ void insert_kernel(MapRef ref, const int *keys, const int *vals, int n, int *n_inserted) {
  int tid = blockIdx.x * blockDim.x + threadIdx.x;
  if (tid < n) {
    if (ref.insert(cuco::pair{keys[tid], vals[tid]})) atomicAdd(n_inserted, 1);
  }
}

template <typename MapRef>
__global__ void verify_kernel(MapRef ref, const int *keys, const int *vals, int n,
                              int *n_found_ok, int *n_value_mismatch) {
  int tid = blockIdx.x * blockDim.x + threadIdx.x;
  if (tid < n) {
    auto found = ref.find(keys[tid]);
    if (found != ref.end()) {
      if (found->second == vals[tid]) {
        atomicAdd(n_found_ok, 1);
      } else {
        atomicAdd(n_value_mismatch, 1);
      }
      // cugraph kv_store 的 insert_and_increment 形态：原子自增 value
      cuda::atomic_ref<int, cuda::thread_scope_device> r{found->second};
      r.fetch_add(1, cuda::memory_order_relaxed);
    }
  }
}

template <typename MapRef>
__global__ void negative_kernel(MapRef ref, int base, int n, int *n_unexpected_found) {
  int tid = blockIdx.x * blockDim.x + threadIdx.x;
  if (tid < n) {
    auto found = ref.find(base + tid);  // 未插入过的 key 段
    if (found != ref.end()) atomicAdd(n_unexpected_found, 1);
  }
}

#define CK(x)                                                                        \
  do {                                                                              \
    cudaError_t e_ = (x);                                                            \
    if (e_ != cudaSuccess) {                                                         \
      printf("S2 CUDA err: %s @line %d\n", cudaGetErrorString(e_), __LINE__);        \
      return 1;                                                                      \
    }                                                                                \
  } while (0)

int main() {
  using Key = int;
  using Value = int;
  std::size_t const capacity = 2 * static_cast<std::size_t>(N);  // 50% load factor

  // cugraph kv_store 同款 probing：linear_probing<1, cuda::hash<Key, murmurhash3_32>>
  auto map = cuco::static_map{
    capacity,
    cuco::empty_key{-1},
    cuco::empty_value{-1},
    cuda::std::equal_to<Key>{},
    cuco::linear_probing<1, cuda::hash<Key, cuda::hash_algorithm::murmurhash3_32>>{}};

  thrust::device_vector<Key> keys(N);
  thrust::sequence(keys.begin(), keys.end(), 0);
  thrust::device_vector<Value> vals(N);
  thrust::sequence(vals.begin(), vals.end(), 100);
  thrust::device_vector<Value> found(N);

  int *d_counters = nullptr;  // [0]=n_inserted [1]=n_found_ok [2]=n_mismatch [3]=n_unexpected
  CK(cudaMalloc(reinterpret_cast<void **>(&d_counters), 4 * sizeof(int)));
  CK(cudaMemset(d_counters, 0, 4 * sizeof(int)));

  constexpr int block = 128;
  int grid = (N + block - 1) / block;

  // 1) device_ref 并发 insert
  auto insert_ref = map.ref(cuco::insert);
  insert_kernel<<<grid, block>>>(insert_ref, keys.data().get(), vals.data().get(), N, d_counters);
  CK(cudaGetLastError());
  CK(cudaDeviceSynchronize());

  // 2) device_ref find/verify + 原子自增
  auto find_ref = map.ref(cuco::find);
  verify_kernel<<<grid, block>>>(find_ref, keys.data().get(), vals.data().get(), N,
                                 d_counters + 1, d_counters + 2);
  CK(cudaGetLastError());
  CK(cudaDeviceSynchronize());

  // 3) 负例：未插入 key 段不应 find 到
  negative_kernel<<<grid, block>>>(find_ref, N, N, d_counters + 3);
  CK(cudaGetLastError());
  CK(cudaDeviceSynchronize());

  // 4) host bulk find 对拍（cugraph 批量 contains/find 面）
  map.find(keys.begin(), keys.end(), found.begin());
  thrust::device_vector<Value> expect(N);
  thrust::sequence(expect.begin(), expect.end(), 101);  // verify 阶段已 +1
  bool bulk_ok = thrust::equal(found.begin(), found.end(), expect.begin());

  int h[4];
  CK(cudaMemcpy(h, d_counters, sizeof(h), cudaMemcpyDeviceToHost));
  printf("S2 device_ref insert : %d/%d [expect %d]\n", h[0], N, N);
  printf("S2 device_ref find   : ok=%d mismatch=%d [expect %d / 0]\n", h[1], h[2], N);
  printf("S2 negative control  : unexpected_found=%d [expect 0]\n", h[3]);
  printf("S2 host bulk find    : %s (values == inserted+1 after atomic increment)\n",
         bulk_ok ? "MATCH" : "MISMATCH");

  bool ok = (h[0] == N) && (h[1] == N) && (h[2] == 0) && (h[3] == 0) && bulk_ok;
  printf("%s\n", ok ? "S2-OK" : "S2-FAIL");
  cudaFree(d_counters);
  return ok ? 0 : 1;
}
