# Recipe: htcore 64-lane warp shuffle 须经 cooperative_groups（原始 CUDA `__shfl_*_sync` 失效）

## 目标缺口

Mars htcore 的 warp（wavefront）= **64 lane**。上游 CUDA 代码普遍用原始
`__shfl_sync / __shfl_xor_sync / __shfl_up_sync / __shfl_down_sync`
做 warp 内通信，其掩码参数类型是 **32 位 `unsigned int`**（如全掩码
`0xffffffff`），且 CUDA 语义里 warp 最大 32 lane。把这类代码原样编到
64-lane 的 htcore 上：

- 掩码只能命名 32 个 lane，**第 32–63 lane 不被纳入 shuffle**；
- `width > 32` 的调用在 htcc 上行为未定义/错误。

后果：warp 归约（`warpReduceAll` 之类 butterfly）、merge/sort network、
top-k 选择、warp 级打包位运算等**全部静默算错**（不崩溃、结果错），或
lane 索引越界触发 `memory violation`。对应缺口台账 **GAPS #23**。

## 探针实证（真机，2026-12-25）

最小复现：64 lane 各持 `lane+1`，做 64-lane butterfly 归约求和，期望
`sum(1..64)=2080`。

**A. 原始 CUDA shuffle（失败）** — `warp64_probe.cu`：

```cuda
__global__ void warpRedSum64(float* out) {
    int lane = threadIdx.x & 63;
    float val = (float)(lane + 1);
    for (int mask = 32; mask > 0; mask >>= 1)
        val += __shfl_xor_sync(0xffffffffu, val, mask, 64);   // 32-bit mask
    if (lane == 0) out[0] = val;
}
```
结果：`warp64_reduce_sum=64.0`（期望 2080）——**错误**。

**B. cooperative_groups（正确）** — `cg64_probe.cu`：

```cuda
#include <cooperative_groups.h>
namespace cg = cooperative_groups;
__global__ void cgRedSum64(float* out) {
    auto tile = cg::tiled_partition<64>(cg::this_thread_block());
    int lane = tile.thread_rank();
    float val = (float)(lane + 1);
    for (int mask = 32; mask > 0; mask >>= 1)
        val += tile.shfl_xor(val, mask);
    if (lane == 0) out[0] = val;
}
```
结果：`cg64_reduce_sum=2080.0` ——**正确**。

结论：htcc 的 cooperative_groups 运行时**支持 64-lane `tiled_partition`**
（绕开原始 CUDA 32 位掩码限制）；原始 `__shfl_*_sync` 不支持。

## 处置

凡是移植到 Mars 的 CUDA 代码用到 warp shuffle/归约，且目标 warp = 64：

1. **首选**：把 warp 内通信改走 `cooperative_groups::tiled_partition<kWarpSize>`
   的 `shfl / shfl_xor / shfl_up / shfl_down`。
2. 库若已有集中式 warp 原语头（单点定义 shfl 族），**只改那一处**即可全局生效。
3. `tiled_partition<N>` 的 N 须编译期常量；block 大小须为 N 的倍数（否则
   partition 不满）。子 warp（`width < kWarpSize`）语义需单独评估。
4. 指针/半精度等特化：指针位转 `long long` 后 shuffle；`half` 位转整型后
   shuffle（CG 整数路径）。

## faiss-mars 应用实例（GAPS #23 转支持）

faiss/gpu 的 warp 原语集中在 `faiss/gpu/utils/WarpShuffles.cuh`
（`shfl/shfl_xor/shfl_up/shfl_down` + 指针特化 + `SHFL_SYNC` 宏）。Mars 适配：

- 全部改写为 `cg::tiled_partition<kWarpSize>(cg::this_thread_block())` 的对应方法；
- 配套 `DeviceDefs.cuh` 置 `kWarpSize = 64`、`StandardGpuResources` 的 warpSize
  断言放行 64、`LoadStoreOperators/PQCodeLoad` 走上游自带 ROCm C++ 路径、
  `PtxUtils.cuh` 位运算/ lane 原语 C++ 化（见 GAPS #6 PTX→ROCm C++ 替代）；
- 真机对拍：`GpuIndexFlatL2` 与 CPU 参考 **逐位一致**
  （`maxdist_err=5.7e-6`、0 不匹配）；`IVFFlat` 对拍 PASS（2026-12-26）
  → Mars faiss-gpu 源码自建跑通、wheel 已发布（v1.16.1-gpu / v1.10.0）。

## 交叉链接

- 缺口台账：`GAPS.md` #23（warp-64 shuffle，⬆️ 转支持）、#6（htcc 内联汇编约束面，
  PTX→ROCm C++ 替代见 `recipes/ptx-rocm-cxx-substitution.md`）
- 平台技能结论节：`mars-hpcc-dev-cpp`（warp 函数 / 内联汇编）、`mars-hpcc-gpu-specs`
  （warp 64 移植调优）——本 recipe 为资产侧，结论双写至技能缺口节。
- 项目：faiss-mars（1.10.0 / 1.16.1 GPU 源码自建路线，见 `mars/GPU.md`）