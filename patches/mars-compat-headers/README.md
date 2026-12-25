# mars-compat-headers —— hcThrust 命名空间/执行策略兼容覆盖头

## 目标缺口

GAPS.md #9 消费侧——SDK hcThrust 将 CUDA 执行策略后端命名空间 `cuda_cub` 重命名为
`hc_cub`；cu-bridge 软链接 `<thrust/system/cuda/execution_policy.h>` 只定义 `thrust::hc_cub`，
而 rmm/cudf/cuco/kvikio 等消费 NVIDIA 名 `thrust::cuda_cub::{execute_on_stream_base,
execute_on_stream_nosync_base}`。本目录置于 include 路径**最前**覆盖该头：引入 hc 后端并
别名 NVIDIA 命名空间名，**消费源码零改动**。

另含兼容面：`cooperative_groups.h` / `cub/` / `format/` / `nvJitLink.h` /
`cccl_mars_builtins.h` / **`cuda/cmath`**（GAPS #14——libcu++ 伞头 + `cuda::ceil_div`）。

## 应用方法

```bash
# include 路径最前（覆盖 cu-bridge 软链接）
export CPLUS_INCLUDE_PATH="<本目录>:${CPLUS_INCLUDE_PATH}"
# 或构建系统：-I<本目录> 置于最前
```

安装态：`/opt/hpcc-patches/include/`（`.run` 安装后由 env.sh/profile.d 注入 CPLUS_INCLUDE_PATH）。

## 验证记录

- **来源项目实证**：cudf-mars / rmm-mars 真机构建——libcudf.so 链接 + pylibcudf 加载、
  rmm exec_policy 消费链经别名解析到 hc 后端。
- 详见 cudf-mars / rmm-mars 仓 `mars/docs/PORT-DIFF.md` 与对应技能。
- **`cuda/cmath`（GAPS #14，真机实证 2026-12-25，cuda-samples-mars main-mars）**：
  vectorAdd 编译 + 运行「Unified Memory: CPU and GPU answers match」；
  simpleAtomicIntrinsics 编译 + 运行（atomicCAS / cuda::std::atomic_ref / cuda::atomic_ref
  三路径结果精确）。兼容头转发 SDK htcc 兼容 `<cuda/std/cmath>` + 自带 `cuda::ceil_div`。

## 来源

cudf-mars（execution_policy 别名 + 兼容头族）；cuda-samples-mars（`cuda/cmath` libcu++ 伞头）。
