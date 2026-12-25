// M1 S5 — static_map/static_set 容器级 warp64 行为验证 + 规模测试 + size() 手术闭环
// 背景（GRAPH_SPIKE_REPORT §2.1/§5.1）：warp 原语级语义已由 S0 640 检查点覆盖（shfl 族=独立
// 32 组与 NVIDIA 一致；ballot/all=仅 lanes 0-31）；本用例补 kernel 级洞——cuco 容器 kernel
// 在 64-lane 硬件上的端到端正确性。
// 关键定界（源码实证）：linear_probing<1>（cugraph 同款）→ cg_size=1 → device_ref
// insert/find/contains/erase 走非 CG 路径（逐线程 probing + atomicCAS，闭包内无 shfl/ballot）；
// CG 路径（group.shfl/ballot/any）仅 cg_size>1 实例化。故预期：结果对 block/warp 配置
// 完全不敏感（线程独立）——本用例以 block ∈ {64,128,256} 三配置对拍验证该不变性。
// 覆盖：① 规模（N=1M，50% 负载因子）insert+find 全对；② block 配置不变性；
//       ③ 负例；④ 重复 key 并发（atomicCAS 去重：恰一胜者）；⑤ size() 手术闭环
//       （TransformReduce→Reduce 等价实现在真 GPU 的数值正确性）；⑥ erase 周期
//       （显式 erased sentinel=-2，tombstone 语义完整断言）+ size() 复核。
#include <cuco/static_map.cuh>
#include <cuco/static_set.cuh>
#include <cuda/functional>  // shim：cuda::hash
#include <cuda/std/cstdint>
#include <thrust/device_vector.h>
#include <thrust/host_vector.h>
#include <cstdio>

constexpr int N = 1 << 20;  // 1M keys（规模测试）

using Map = cuco::static_map<int32_t, int32_t, cuco::extent<std::size_t>,
    cuda::thread_scope_device, cuda::std::equal_to<int32_t>,
    cuco::linear_probing<1, cuda::hash<int32_t, cuda::hash_algorithm::murmurhash3_32>>,
    cuco::cuda_allocator<cuco::pair<int32_t, int32_t>>, cuco::storage<1>>;

using Set = cuco::static_set<int32_t, cuco::extent<std::size_t>, cuda::thread_scope_device,
    cuda::std::equal_to<int32_t>,
    cuco::linear_probing<1, cuda::hash<int32_t, cuda::hash_algorithm::murmurhash3_32>>,
    cuco::cuda_allocator<int32_t>, cuco::storage<1>>;

template <typename Ref>
__global__ void insert_kernel(Ref ref, const int32_t* keys, const int32_t* vals, int n,
                              int* n_inserted) {
  int tid = blockIdx.x * blockDim.x + threadIdx.x;
  if (tid < n) {
    if (ref.insert(cuco::pair<int32_t, int32_t>{keys[tid], vals[tid]})) atomicAdd(n_inserted, 1);
  }
}

template <typename Ref>
__global__ void insert_key_kernel(Ref ref, const int32_t* keys, int n, int* n_inserted) {
  int tid = blockIdx.x * blockDim.x + threadIdx.x;
  if (tid < n) {
    if (ref.insert(keys[tid])) atomicAdd(n_inserted, 1);
  }
}

template <typename Ref>
__global__ void verify_kernel(Ref ref, const int32_t* keys, const int32_t* vals, int n,
                              int* n_ok, int* n_mismatch) {
  int tid = blockIdx.x * blockDim.x + threadIdx.x;
  if (tid < n) {
    auto found = ref.find(keys[tid]);
    if (found != ref.end()) {
      if (found->second == vals[tid]) atomicAdd(n_ok, 1);
      else atomicAdd(n_mismatch, 1);
    } else {
      atomicAdd(n_mismatch, 1);
    }
  }
}

template <typename Ref>
__global__ void contains_kernel(Ref ref, const int32_t* keys, int n,
                                int* n_in, int* n_out) {
  int tid = blockIdx.x * blockDim.x + threadIdx.x;
  if (tid < n) {
    if (ref.contains(keys[tid])) atomicAdd(n_in, 1);
    else atomicAdd(n_out, 1);
  }
}

template <typename Ref>
__global__ void erase_kernel(Ref ref, const int32_t* keys, int n, int* n_erased) {
  int tid = blockIdx.x * blockDim.x + threadIdx.x;
  if (tid < n) {
    if (ref.erase(keys[tid])) atomicAdd(n_erased, 1);
  }
}

// 重复 key 并发：2n 线程插 n 个唯一 key（每 key 两线程竞争）→ 恰 n 胜者
template <typename Ref>
__global__ void dup_insert_kernel(Ref ref, const int32_t* keys, int n, int* n_inserted) {
  int tid = blockIdx.x * blockDim.x + threadIdx.x;
  if (tid < 2 * n) {
    int32_t k = keys[tid % n];  // 每 key 两个竞争线程
    if (ref.insert(cuco::pair<int32_t, int32_t>{k, k})) atomicAdd(n_inserted, 1);
  }
}

#define CK(x)                                                                        \
  do {                                                                              \
    cudaError_t e_ = (x);                                                            \
    if (e_ != cudaSuccess) {                                                         \
      printf("S5 CUDA err: %s @line %d\n", cudaGetErrorString(e_), __LINE__);        \
      return 1;                                                                     \
    }                                                                               \
  } while (0)

// 单轮 insert+verify（给定 block 配置）→ 返回失败数
static int run_round(Map& map, const int32_t* d_keys, const int32_t* d_vals, int block,
                     int* h_cnt /*[0..2] inserted/find_ok/mismatch*/) {
  int* d_cnt = nullptr;
  CK(cudaMalloc(reinterpret_cast<void**>(&d_cnt), 3 * sizeof(int)));
  CK(cudaMemset(d_cnt, 0, 3 * sizeof(int)));
  int grid = (N + block - 1) / block;
  auto ins_ref = map.ref(cuco::insert);
  insert_kernel<<<grid, block>>>(ins_ref, d_keys, d_vals, N, d_cnt);
  CK(cudaGetLastError());
  CK(cudaDeviceSynchronize());
  auto find_ref = map.ref(cuco::find);
  verify_kernel<<<grid, block>>>(find_ref, d_keys, d_vals, N, d_cnt + 1, d_cnt + 2);
  CK(cudaGetLastError());
  CK(cudaDeviceSynchronize());
  CK(cudaMemcpy(h_cnt, d_cnt, 3 * sizeof(int), cudaMemcpyDeviceToHost));
  cudaFree(d_cnt);
  return (h_cnt[0] == N && h_cnt[1] == N && h_cnt[2] == 0) ? 0 : 1;
}

int main() {
  int failures = 0;
  std::size_t const capacity = 2 * static_cast<std::size_t>(N);  // 50% load factor

  thrust::host_vector<int32_t> h_keys(N), h_vals(N);
  for (int i = 0; i < N; ++i) { h_keys[i] = i; h_vals[i] = 100 + i; }
  thrust::device_vector<int32_t> d_keys = h_keys;
  thrust::device_vector<int32_t> d_vals = h_vals;

  // ① + ② 规模 + block 配置不变性（三配置各一 fresh container，结果必须一致）
  for (int block : {64, 128, 256}) {
    Map map{capacity, cuco::empty_key<int32_t>{-1}, cuco::empty_value<int32_t>{-1},
            cuda::std::equal_to<int32_t>{},
            cuco::linear_probing<1, cuda::hash<int32_t, cuda::hash_algorithm::murmurhash3_32>>{}};
    int h[3] = {0};
    int rc = run_round(map, d_keys.data().get(), d_vals.data().get(), block, h);
    printf("S5 block=%3d : inserted=%d/%d find_ok=%d mismatch=%d [expect %d/%d/0] %s\n",
           block, h[0], N, h[1], h[2], N, N, rc == 0 ? "OK" : "FAIL");
    if (rc != 0) failures++;
  }

  // ③④⑤⑥ 负例 + 重复并发 + size() + erase 周期（erased sentinel=-2 显式，tombstone 语义）
  {
    Map map{capacity,
            cuco::empty_key<int32_t>{-1},
            cuco::empty_value<int32_t>{-1},
            cuco::erased_key<int32_t>{-2},
            cuda::std::equal_to<int32_t>{},
            cuco::linear_probing<1, cuda::hash<int32_t, cuda::hash_algorithm::murmurhash3_32>>{}};
    constexpr int block = 128;
    int grid = (N + block - 1) / block;

    // 计数器：[0]=inserted [1]=dup_inserted [2]=erased [3]=neg_unexpected [4]=neg_missing
    //         [5]=erase_unexpected_found [6]=survivor_missing
    int* d_cnt = nullptr;
    CK(cudaMalloc(reinterpret_cast<void**>(&d_cnt), 7 * sizeof(int)));
    CK(cudaMemset(d_cnt, 0, 7 * sizeof(int)));

    auto ins_ref = map.ref(cuco::insert);
    insert_kernel<<<grid, block>>>(ins_ref, d_keys.data().get(), d_vals.data().get(), N, d_cnt);
    CK(cudaGetLastError());
    CK(cudaDeviceSynchronize());

    // ⑤ size() 手术闭环：插入 N 个唯一 key 后 size == N（TransformReduce→Reduce 等价实现）
    auto sz_full = map.size();
    printf("S5 size() after insert : %zu [expect %d] %s\n",
           static_cast<std::size_t>(sz_full), N,
           static_cast<std::size_t>(sz_full) == static_cast<std::size_t>(N) ? "OK" : "FAIL");
    if (static_cast<std::size_t>(sz_full) != static_cast<std::size_t>(N)) failures++;

    // ③ 负例：keys N..2N-1 不应 contains
    thrust::host_vector<int32_t> h_miss(N);
    for (int i = 0; i < N; ++i) h_miss[i] = N + i;
    thrust::device_vector<int32_t> d_miss = h_miss;
    auto cont_ref = map.ref(cuco::contains);
    contains_kernel<<<grid, block>>>(cont_ref, d_miss.data().get(), N, d_cnt + 3, d_cnt + 4);
    CK(cudaGetLastError());
    CK(cudaDeviceSynchronize());

    // ④ 重复并发：fresh 容器（上方已插满同批 key，同容器重插必全 false 无意义）——
    //    2N 线程竞争插 N 唯一 key → atomicCAS 去重恰 N 胜者
    {
      Map dupmap{capacity, cuco::empty_key<int32_t>{-1}, cuco::empty_value<int32_t>{-1},
                 cuda::std::equal_to<int32_t>{},
                 cuco::linear_probing<1, cuda::hash<int32_t, cuda::hash_algorithm::murmurhash3_32>>{}};
      int* d_dup = nullptr;
      CK(cudaMalloc(reinterpret_cast<void**>(&d_dup), sizeof(int)));
      CK(cudaMemset(d_dup, 0, sizeof(int)));
      auto dup_ref = dupmap.ref(cuco::insert);
      dup_insert_kernel<<<(2 * N + block - 1) / block, block>>>(
          dup_ref, d_keys.data().get(), N, d_dup);
      CK(cudaGetLastError());
      CK(cudaDeviceSynchronize());
      CK(cudaMemcpy(d_cnt + 1, d_dup, sizeof(int), cudaMemcpyDeviceToHost));
      cudaFree(d_dup);
    }

    // ⑥ erase 周期：erased sentinel=-2 ≠ empty=-1 → tombstone 不断 probe 链
    auto erase_ref = map.ref(cuco::erase);
    erase_kernel<<<(N / 2 + block - 1) / block, block>>>(
        erase_ref, d_keys.data().get(), N / 2, d_cnt + 2);
    CK(cudaGetLastError());
    CK(cudaDeviceSynchronize());

    // erased 段 [0, N/2) 不应 contains；survivor 段 [N/2, N) 应全部 contains
    // （tombstone 语义：probe 穿过 erased 槽继续）
    thrust::device_vector<int32_t> d_erased_half(N / 2);
    thrust::host_vector<int32_t> h_eh(N / 2);
    for (int i = 0; i < N / 2; ++i) h_eh[i] = i;
    d_erased_half = h_eh;
    contains_kernel<<<(N / 2 + block - 1) / block, block>>>(
        cont_ref, d_erased_half.data().get(), N / 2, d_cnt + 5, d_cnt);
    CK(cudaGetLastError());
    CK(cudaDeviceSynchronize());

    int h[7];
    CK(cudaMemcpy(h, d_cnt, sizeof(h), cudaMemcpyDeviceToHost));
    printf("S5 negative control : unexpected=%d missing=%d [expect 0 / %d] %s\n",
           h[3], h[4], N, (h[3] == 0 && h[4] == N) ? "OK" : "FAIL");
    if (!(h[3] == 0 && h[4] == N)) failures++;
    printf("S5 dup concurrency  : dup_inserted=%d/%d [expect %d; atomicCAS 恰一胜者] %s\n",
           h[1], N, N, h[1] == N ? "OK" : "FAIL");
    if (h[1] != N) failures++;
    printf("S5 erase            : erased=%d/%d [expect %d] %s\n",
           h[2], N / 2, N / 2, h[2] == N / 2 ? "OK" : "FAIL");
    if (h[2] != N / 2) failures++;
    printf("S5 erased-half gone : unexpected_found=%d [expect 0; tombstone probe 不断链] %s\n",
           h[5], h[5] == 0 ? "OK" : "FAIL");
    if (h[5] != 0) failures++;

    // erase 后 size() == N/2（erased 槽不计 filled）
    auto sz_after = map.size();
    printf("S5 size() after erase : %zu [expect %d] %s\n",
           static_cast<std::size_t>(sz_after), N / 2,
           static_cast<std::size_t>(sz_after) == static_cast<std::size_t>(N / 2) ? "OK" : "FAIL");
    if (static_cast<std::size_t>(sz_after) != static_cast<std::size_t>(N / 2)) failures++;

    // survivor contains 复核（d_cnt[6] 复用为 survivor_missing）
    thrust::device_vector<int32_t> d_surv(N / 2);
    thrust::host_vector<int32_t> h_sv(N / 2);
    for (int i = 0; i < N / 2; ++i) h_sv[i] = N / 2 + i;
    d_surv = h_sv;
    int* d_swing = nullptr;
    CK(cudaMalloc(reinterpret_cast<void**>(&d_swing), 2 * sizeof(int)));
    CK(cudaMemset(d_swing, 0, 2 * sizeof(int)));
    contains_kernel<<<(N / 2 + block - 1) / block, block>>>(
        cont_ref, d_surv.data().get(), N / 2, d_swing + 1, d_swing);
    CK(cudaGetLastError());
    CK(cudaDeviceSynchronize());
    int hs[2];
    CK(cudaMemcpy(hs, d_swing, sizeof(hs), cudaMemcpyDeviceToHost));
    printf("S5 survivor contains : ok=%d missing=%d [expect %d / 0] %s\n",
           hs[1], hs[0], N / 2, (hs[0] == 0 && hs[1] == N / 2) ? "OK" : "FAIL");
    if (!(hs[0] == 0 && hs[1] == N / 2)) failures++;
    cudaFree(d_swing);
    cudaFree(d_cnt);
  }

  // ⑦ static_set 同款实例化（cugraph key_store 形态）规模冒烟：N=256K
  {
    constexpr int NS = 1 << 18;
    Set set{2 * static_cast<std::size_t>(NS), cuco::empty_key<int32_t>{-1},
            cuda::std::equal_to<int32_t>{},
            cuco::linear_probing<1, cuda::hash<int32_t, cuda::hash_algorithm::murmurhash3_32>>{}};
    thrust::host_vector<int32_t> h_k(NS);
    for (int i = 0; i < NS; ++i) h_k[i] = i;
    thrust::device_vector<int32_t> d_k = h_k;
    int* d_cnt = nullptr;  // [0]=inserted [1]=contains [2]=not_contains
    CK(cudaMalloc(reinterpret_cast<void**>(&d_cnt), 3 * sizeof(int)));
    CK(cudaMemset(d_cnt, 0, 3 * sizeof(int)));
    constexpr int block = 256;
    auto ins_ref = set.ref(cuco::insert);
    insert_key_kernel<<<(NS + block - 1) / block, block>>>(
        ins_ref, d_k.data().get(), NS, d_cnt);
    CK(cudaGetLastError());
    CK(cudaDeviceSynchronize());
    auto cont_ref = set.ref(cuco::contains);
    contains_kernel<<<(NS + block - 1) / block, block>>>(cont_ref, d_k.data().get(), NS,
                                                         d_cnt + 1, d_cnt + 2);
    CK(cudaGetLastError());
    CK(cudaDeviceSynchronize());
    int h[3];
    CK(cudaMemcpy(h, d_cnt, sizeof(h), cudaMemcpyDeviceToHost));
    auto sz = set.size();
    bool ok = (h[0] == NS && h[1] == NS && h[2] == 0 &&
               static_cast<std::size_t>(sz) == static_cast<std::size_t>(NS));
    printf("S5 static_set %dK  : inserted=%d contains=%d/%d size=%zu %s\n",
           NS / 1024, h[0], h[1], NS, static_cast<std::size_t>(sz), ok ? "OK" : "FAIL");
    if (!ok) failures++;
    cudaFree(d_cnt);
  }

  printf("%s (failures=%d)\n", failures == 0 ? "S5-OK" : "S5-FAIL", failures);
  return failures == 0 ? 0 : 1;
}