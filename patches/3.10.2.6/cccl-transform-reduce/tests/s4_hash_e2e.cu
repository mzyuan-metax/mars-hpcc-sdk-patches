// M1 S4 — cuda::hash shim 端到端（第 10 墙解除后补验项）：
//   ① host 侧 canonical MurmurHash3_x86_32 独立转写（全长度 body+tail+fmix32，seed 参数化）
//      —— 自校验向量：murmur("", seed=0) == 0（Appleby 公开算法确定值）；
//   ② device 侧 cuda::hash<int32_t, murmurhash3_32>（shim）对 65536 个 key 与 host 参考
//      逐位对拍（int32/uint32 = cugraph key_store 实际使用面，要求位一致）；
//   ③ uint64 形态（shim=两半 XOR 近似）仅验证可编译/可运行/确定性/分布合理性；
//   ④ 默认哈希路径（cuco::default_hash_function = cuda::hash<xxhash_32>，shim 同实现顶替）
//      走 static_map 实例化 + device_ref insert/contains 冒烟。
// 正确性口径：桶分布不要求与 NVIDIA 位一致（shim 注释已声明）；int32 面要求与
// canonical 算法位一致（shim 即 canonical 单块特化）。
#include <cuco/static_map.cuh>
#include <cuco/hash_functions.cuh>
#include <cuda/functional>  // shim：cuda::hash + hash_algorithm
#include <cuda/std/cstdint>
#include <thrust/device_vector.h>
#include <thrust/host_vector.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>

// ---------- host canonical 参考实现（独立转写） ----------
static uint32_t ref_fmix32(uint32_t h) {
  h ^= h >> 16; h *= 0x85ebca6bu; h ^= h >> 13; h *= 0xc2b2ae35u; h ^= h >> 16; return h;
}
static uint32_t ref_murmur3_32(const uint8_t* data, size_t len, uint32_t seed) {
  const uint32_t c1 = 0xcc9e2d51u, c2 = 0x1b873593u;
  uint32_t h1 = seed;
  size_t const nblocks = len / 4;
  for (size_t i = 0; i < nblocks; ++i) {
    uint32_t k1 = 0;
    std::memcpy(&k1, data + i * 4, 4);  // little-endian load
    k1 *= c1; k1 = (k1 << 15) | (k1 >> 17); k1 *= c2;
    h1 ^= k1; h1 = (h1 << 13) | (h1 >> 19); h1 = h1 * 5u + 0xe6546b64u;
  }
  const uint8_t* tail = data + nblocks * 4;
  uint32_t k1 = 0;
  switch (len & 3) {
    case 3: k1 ^= static_cast<uint32_t>(tail[2]) << 16; [[fallthrough]];
    case 2: k1 ^= static_cast<uint32_t>(tail[1]) << 8; [[fallthrough]];
    case 1: k1 ^= tail[0];
      k1 *= c1; k1 = (k1 << 15) | (k1 >> 17); k1 *= c2; h1 ^= k1;
      break;
    default: break;
  }
  h1 ^= static_cast<uint32_t>(len);
  return ref_fmix32(h1);
}

// ---------- device kernel ----------
__global__ void hash32_kernel(const int32_t* keys, uint32_t* out, int n) {
  int tid = blockIdx.x * blockDim.x + threadIdx.x;
  if (tid < n) {
    cuda::hash<int32_t, cuda::hash_algorithm::murmurhash3_32> h{};
    out[tid] = h(keys[tid]);
  }
}
__global__ void hash64_kernel(const int64_t* keys, uint32_t* out, int n) {
  int tid = blockIdx.x * blockDim.x + threadIdx.x;
  if (tid < n) {
    cuda::hash<int64_t, cuda::hash_algorithm::murmurhash3_32> h{};
    out[tid] = h(keys[tid]);
  }
}

// 默认哈希（xxhash_32 顶替）容器冒烟：device_ref insert + contains
using SmokeMap = cuco::static_map<int32_t, int32_t, cuco::extent<std::size_t>,
    cuda::thread_scope_device, cuda::std::equal_to<int32_t>,
    cuco::linear_probing<1, cuco::default_hash_function<int32_t>>,
    cuco::cuda_allocator<cuco::pair<int32_t, int32_t>>, cuco::storage<1>>;

template <typename Ref>
__global__ void smoke_insert_kernel(Ref ref,
    const int32_t* keys, int n, int* n_inserted) {
  int tid = blockIdx.x * blockDim.x + threadIdx.x;
  if (tid < n) {
    if (ref.insert(cuco::pair<int32_t, int32_t>{keys[tid], keys[tid] * 2})) {
      atomicAdd(n_inserted, 1);
    }
  }
}
template <typename Ref>
__global__ void smoke_contains_kernel(Ref ref,
    const int32_t* keys, int n, int* n_found, int* n_missing) {
  int tid = blockIdx.x * blockDim.x + threadIdx.x;
  if (tid < n) {
    if (ref.contains(keys[tid])) { atomicAdd(n_found, 1); } else { atomicAdd(n_missing, 1); }
  }
}

#define CK(x)                                                                        \
  do {                                                                              \
    cudaError_t e_ = (x);                                                            \
    if (e_ != cudaSuccess) {                                                         \
      printf("S4 CUDA err: %s @line %d\n", cudaGetErrorString(e_), __LINE__);        \
      return 1;                                                                     \
    }                                                                               \
  } while (0)

int main() {
  int failures = 0;

  // ① host 参考自校验：空输入 seed=0 → 0（canonical 确定值）
  uint32_t empty_h = ref_murmur3_32(reinterpret_cast<const uint8_t*>(""), 0, 0);
  printf("S4 ref self-check  : murmur(\"\",0,0) = 0x%08x [expect 0x00000000] %s\n",
         empty_h, empty_h == 0 ? "OK" : "FAIL");
  if (empty_h != 0) failures++;

  // ② int32 面位一致对拍（65536 keys）
  constexpr int N = 65536;
  thrust::host_vector<int32_t> h_keys(N);
  for (int i = 0; i < N; ++i) h_keys[i] = static_cast<int32_t>(i * 7919 - 30000);  // 含负数
  thrust::device_vector<int32_t> d_keys = h_keys;
  thrust::device_vector<uint32_t> d_hash(N);
  constexpr int block = 128;
  int grid = (N + block - 1) / block;
  hash32_kernel<<<grid, block>>>(d_keys.data().get(), d_hash.data().get(), N);
  CK(cudaGetLastError());
  CK(cudaDeviceSynchronize());
  thrust::host_vector<uint32_t> h_hash = d_hash;

  int mismatch = 0;
  uint64_t sum = 0, hist[1024] = {0};
  for (int i = 0; i < N; ++i) {
    uint32_t refv = ref_murmur3_32(reinterpret_cast<const uint8_t*>(&h_keys[i]), 4, 0);
    if (refv != h_hash[i]) { if (mismatch < 3) printf("  mismatch key=%d ref=0x%08x got=0x%08x\n", h_keys[i], refv, h_hash[i]); mismatch++; }
    sum += h_hash[i];
    hist[h_hash[i] % 1024]++;
  }
  uint64_t hmin = ~0ull, hmax = 0;
  for (int b = 0; b < 1024; ++b) { if (hist[b] < hmin) hmin = hist[b]; if (hist[b] > hmax) hmax = hist[b]; }
  double expect = static_cast<double>(N) / 1024.0;
  printf("S4 int32 bit-exact : mismatch=%d/%d [expect 0]\n", mismatch, N);
  printf("S4 distribution    : mean=%.1f min=%llu max=%llu (expect ~%.1f, chi2-ish spread OK)\n",
         static_cast<double>(sum) / N,
         static_cast<unsigned long long>(hmin), static_cast<unsigned long long>(hmax), expect);
  if (mismatch != 0) failures++;
  // 分布 sanity：最大桶不超过期望 3 倍（murmur 质量粗检）
  if (static_cast<double>(hmax) > 3.0 * expect) { printf("S4 distribution FAIL (clustering)\n"); failures++; }

  // ③ uint64 形态：确定性 + 分布（近似实现，不要求位一致）
  constexpr int M = 4096;
  thrust::host_vector<int64_t> h_keys64(M);
  for (int i = 0; i < M; ++i) h_keys64[i] = static_cast<int64_t>(i) * 0x9E3779B97F4A7C15ll;
  thrust::device_vector<int64_t> d_keys64 = h_keys64;
  thrust::device_vector<uint32_t> d_hash64(M);
  hash64_kernel<<<(M + block - 1) / block, block>>>(d_keys64.data().get(), d_hash64.data().get(), M);
  CK(cudaGetLastError());
  CK(cudaDeviceSynchronize());
  thrust::host_vector<uint32_t> h_hash64 = d_hash64;
  int nonzero = 0;
  for (int i = 0; i < M; ++i) if (h_hash64[i] != 0) nonzero++;
  printf("S4 uint64 form     : nonzero=%d/%d [expect ~all; approx impl, no bit-exact claim]\n",
         nonzero, M);
  if (nonzero < M / 2) { printf("S4 uint64 FAIL\n"); failures++; }

  // ④ 默认哈希路径容器冒烟（static_map + default_hash_function + device_ref）
  {
    constexpr int K = 1024;
    SmokeMap map{2 * static_cast<std::size_t>(K), cuco::empty_key<int32_t>{-1},
                 cuco::empty_value<int32_t>{-1}, cuda::std::equal_to<int32_t>{},
                 cuco::linear_probing<1, cuco::default_hash_function<int32_t>>{}};
    thrust::host_vector<int32_t> h_k(K);
    for (int i = 0; i < K; ++i) h_k[i] = i;
    thrust::device_vector<int32_t> d_k = h_k;
    int* d_cnt = nullptr;  // [0]=inserted [1]=contains_ok [2]=contains_miss
    CK(cudaMalloc(reinterpret_cast<void**>(&d_cnt), 3 * sizeof(int)));
    CK(cudaMemset(d_cnt, 0, 3 * sizeof(int)));
    smoke_insert_kernel<<<(K + block - 1) / block, block>>>(
        map.ref(cuco::insert), d_k.data().get(), K, d_cnt);
    CK(cudaGetLastError());
    CK(cudaDeviceSynchronize());
    smoke_contains_kernel<<<(K + block - 1) / block, block>>>(
        map.ref(cuco::contains), d_k.data().get(), K, d_cnt + 1, d_cnt + 2);
    CK(cudaGetLastError());
    CK(cudaDeviceSynchronize());
    int h[3];
    CK(cudaMemcpy(h, d_cnt, sizeof(h), cudaMemcpyDeviceToHost));
    printf("S4 default-hash map : inserted=%d/%d contains=%d/%d miss=%d [expect %d/%d/0]\n",
           h[0], K, h[1], K, h[2], K, K);
    if (h[0] != K || h[1] != K || h[2] != 0) failures++;
    cudaFree(d_cnt);
  }

  printf("%s (failures=%d)\n", failures == 0 ? "S4-OK" : "S4-FAIL", failures);
  return failures == 0 ? 0 : 1;
}
