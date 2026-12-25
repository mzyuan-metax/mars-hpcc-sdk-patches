// M1 S6 — 遍历面 e2e（任务要求"build/insert/lookup/erase/遍历"之遍历项）：
//   ① bulk insert（host→device 全量插入，cub::BlockReduce 计数路径，CGSize=1 非 CG 分支）；
//   ② 遍历双路径：
//      · static_map：for_each_async（hcCUB DeviceFor::ForEachCopyN——filled 槽全遍历回调计数）；
//      · static_set：retrieve_all（hcCUB DeviceSelect::If + counting/transform iterator 栈，
//        单输出无 zip——与 size() 手术同栈的供应商路径真 GPU 验证）。
//      ⚠ 新缺口定界（第 12 项）：static_map::retrieve_all 双输出走 thrust::make_zip_iterator，
//        hcThrust tuple_of_iterator_references 缺 tuple-protocol 转换赋值
//        （cuda::std::tuple<int,int> → zip reference 无 viable '='）= 供应商 hcThrust 代际缺口，
//        与 hcCUB TransformReduce 同性质（include 层不可达）；不在 cugraph cuco 使用面
//        （spike 勘察：device_ref contains/insert/find + host bulk contains/find）→ 不阻塞
//        里程碑 1 门；证据 logs/s6_traversal_compile.log（zip 版）；处置=记录+for_each 替代。
//   ③ host bulk contains（cugraph 批量 contains 面）正/负例。
// 校验口径：for_each 计数 == N；retrieve_all 输出集合 == 插入集合（排序对拍 sequence）；
// bulk contains 正例全 true / 负例全 false。static_map + static_set 双容器。
#include <cuco/static_map.cuh>
#include <cuco/static_set.cuh>
#include <cuda/functional>  // shim：cuda::hash
#include <cuda/std/cstdint>
#include <thrust/device_vector.h>
#include <thrust/host_vector.h>
#include <thrust/sort.h>
#include <thrust/sequence.h>
#include <thrust/equal.h>
#include <thrust/count.h>
#include <cstdio>

constexpr int N = 1 << 16;  // 65536

using Map = cuco::static_map<int32_t, int32_t, cuco::extent<std::size_t>,
    cuda::thread_scope_device, cuda::std::equal_to<int32_t>,
    cuco::linear_probing<1, cuda::hash<int32_t, cuda::hash_algorithm::murmurhash3_32>>,
    cuco::cuda_allocator<cuco::pair<int32_t, int32_t>>, cuco::storage<1>>;

using Set = cuco::static_set<int32_t, cuco::extent<std::size_t>, cuda::thread_scope_device,
    cuda::std::equal_to<int32_t>,
    cuco::linear_probing<1, cuda::hash<int32_t, cuda::hash_algorithm::murmurhash3_32>>,
    cuco::cuda_allocator<int32_t>, cuco::storage<1>>;

#define CK(x)                                                                        \
  do {                                                                              \
    cudaError_t e_ = (x);                                                            \
    if (e_ != cudaSuccess) {                                                         \
      printf("S6 CUDA err: %s @line %d\n", cudaGetErrorString(e_), __LINE__);        \
      return 1;                                                                     \
    }                                                                               \
  } while (0)

int main() {
  int failures = 0;
  std::size_t const capacity = 2 * static_cast<std::size_t>(N);

  // ---------- static_map：bulk insert → retrieve_all → 对拍 ----------
  {
    Map map{capacity, cuco::empty_key<int32_t>{-1}, cuco::empty_value<int32_t>{-1},
            cuda::std::equal_to<int32_t>{},
            cuco::linear_probing<1, cuda::hash<int32_t, cuda::hash_algorithm::murmurhash3_32>>{}};

    // ① bulk insert：pair{key=i, value=100+i}
    thrust::host_vector<cuco::pair<int32_t, int32_t>> h_pairs(N);
    for (int i = 0; i < N; ++i) h_pairs[i] = cuco::pair<int32_t, int32_t>{i, 100 + i};
    thrust::device_vector<cuco::pair<int32_t, int32_t>> d_pairs = h_pairs;
    auto n_ins = map.insert(d_pairs.begin(), d_pairs.end());
    printf("S6 map bulk insert : %zu/%d [expect %d] %s\n",
           static_cast<std::size_t>(n_ins), N, N,
           static_cast<std::size_t>(n_ins) == static_cast<std::size_t>(N) ? "OK" : "FAIL");
    if (static_cast<std::size_t>(n_ins) != static_cast<std::size_t>(N)) failures++;

    auto sz = map.size();
    if (static_cast<std::size_t>(sz) != static_cast<std::size_t>(N)) {
      printf("S6 map size() after bulk insert : %zu [expect %d] FAIL\n",
             static_cast<std::size_t>(sz), N);
      failures++;
    }

    // ② 遍历：for_each_async（DeviceFor::ForEachCopyN；回调仅对 filled 槽调用→计数==N；
    //    回调内同步校验槽内容合法性：key>=0 且 value==100+key）
    int* d_foreach = nullptr;
    CK(cudaMalloc(reinterpret_cast<void**>(&d_foreach), sizeof(int)));
    CK(cudaMemset(d_foreach, 0, sizeof(int)));
    map.for_each_async(
        [d_foreach] __device__(cuco::pair<int32_t, int32_t> const& slot) {
          if (slot.first >= 0 && slot.second == 100 + slot.first) {
            atomicAdd(d_foreach, 1);
          }
        });
    CK(cudaDeviceSynchronize());
    int h_fe = -1;
    CK(cudaMemcpy(&h_fe, d_foreach, sizeof(int), cudaMemcpyDeviceToHost));
    printf("S6 map for_each traverse: valid_filled=%d [expect %d] %s\n",
           h_fe, N, h_fe == N ? "OK" : "FAIL");
    if (h_fe != N) failures++;
    CK(cudaFree(d_foreach));

    // ③ host bulk contains：正例 0..N-1 / 负例 N..2N-1
    thrust::device_vector<int32_t> q_pos(N), q_neg(N), flag_pos(N), flag_neg(N);
    thrust::sequence(q_pos.begin(), q_pos.end(), 0);
    thrust::sequence(q_neg.begin(), q_neg.end(), N);
    map.contains(q_pos.begin(), q_pos.end(), flag_pos.begin());
    map.contains(q_neg.begin(), q_neg.end(), flag_neg.begin());
    auto pos_ok = thrust::count(flag_pos.begin(), flag_pos.end(), true) == N;
    auto neg_ok = thrust::count(flag_neg.begin(), flag_neg.end(), false) == N;
    printf("S6 map bulk contains: pos=%s neg=%s %s\n",
           pos_ok ? "ALL-TRUE" : "FAIL", neg_ok ? "ALL-FALSE" : "FAIL",
           (pos_ok && neg_ok) ? "OK" : "FAIL");
    if (!(pos_ok && neg_ok)) failures++;
  }

  // ---------- static_set：bulk insert → retrieve_all → 对拍 ----------
  {
    Set set{capacity, cuco::empty_key<int32_t>{-1}, cuda::std::equal_to<int32_t>{},
            cuco::linear_probing<1, cuda::hash<int32_t, cuda::hash_algorithm::murmurhash3_32>>{}};

    thrust::host_vector<int32_t> h_keys(N);
    for (int i = 0; i < N; ++i) h_keys[i] = i;
    thrust::device_vector<int32_t> d_keys = h_keys;
    auto n_ins = set.insert(d_keys.begin(), d_keys.end());
    printf("S6 set bulk insert : %zu/%d [expect %d] %s\n",
           static_cast<std::size_t>(n_ins), N, N,
           static_cast<std::size_t>(n_ins) == static_cast<std::size_t>(N) ? "OK" : "FAIL");
    if (static_cast<std::size_t>(n_ins) != static_cast<std::size_t>(N)) failures++;

    thrust::device_vector<int32_t> kout(N);
    auto k_end = set.retrieve_all(kout.begin());
    auto k_count = k_end - kout.begin();
    bool cnt_ok = (k_count == N);
    printf("S6 set retrieve_all: keys=%d [expect %d] %s\n",
           static_cast<int>(k_count), N, cnt_ok ? "OK" : "FAIL");
    if (!cnt_ok) failures++;

    if (cnt_ok) {
      thrust::device_vector<int32_t> ks = kout;
      thrust::sort(ks.begin(), ks.end());
      thrust::device_vector<int32_t> expect(N);
      thrust::sequence(expect.begin(), expect.end(), 0);
      bool set_ok = thrust::equal(ks.begin(), ks.end(), expect.begin());
      printf("S6 set retrieve set : %s %s\n", set_ok ? "MATCH" : "MISMATCH",
             set_ok ? "OK" : "FAIL");
      if (!set_ok) failures++;
    }

    thrust::device_vector<int32_t> q_pos(N), q_neg(N), flag_pos(N), flag_neg(N);
    thrust::sequence(q_pos.begin(), q_pos.end(), 0);
    thrust::sequence(q_neg.begin(), q_neg.end(), N);
    set.contains(q_pos.begin(), q_pos.end(), flag_pos.begin());
    set.contains(q_neg.begin(), q_neg.end(), flag_neg.begin());
    auto pos_ok = thrust::count(flag_pos.begin(), flag_pos.end(), true) == N;
    auto neg_ok = thrust::count(flag_neg.begin(), flag_neg.end(), false) == N;
    printf("S6 set bulk contains: pos=%s neg=%s %s\n",
           pos_ok ? "ALL-TRUE" : "FAIL", neg_ok ? "ALL-FALSE" : "FAIL",
           (pos_ok && neg_ok) ? "OK" : "FAIL");
    if (!(pos_ok && neg_ok)) failures++;
  }

  printf("%s (failures=%d)\n", failures == 0 ? "S6-OK" : "S6-FAIL", failures);
  return failures == 0 ? 0 : 1;
}
