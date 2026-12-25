# patches/ —— 补丁族索引（main 开发线）

> 组织方式（main 分支开发线）：补丁族平铺，**不带 SDK 版本目录**——版本维度由 git 承载：
> main = 开发线；补丁真机验证完成后切 **SDK 版本分支**（`sdk-<SDK版本>`）+ 同名 tag + Release
> （命名约定见 AGENTS.md §2）。旧版本分支冻结；厂商平台级更新（新 SDK）后探针套件重跑、
> 结论重新定界，不自动外推。
> 应用总则：各 apply 脚本幂等（marker 防重入）；由消费项目构建系统接线（不改 SDK 安装树）；
> 验证记录见各族 README。缺口背景见根 [GAPS.md](../GAPS.md)。

| 补丁族 | 目标缺口（GAPS.md #） | 形态 | 来源项目 | 状态 |
|---|---|---|---|---|
| `cccl-transform-reduce/` | hcCUB `TransformReduce` 代际缺口（#10） | cuco 源手术包（patches + overlay + apply + tests） | cugraph-mars M1 | ✅ 真卡 e2e 闭环 |
| `cccl-iota-diff/` | htcc `__int128` 表达式 × counting_iterator（#7） | staged CCCL 单行补丁（python，幂等） | cuml-mars W-C1 | ✅ 真机验证 |
| `mars-compat-headers/` | hcThrust 命名空间/执行策略代际差（#9 消费侧） | include 路径头部覆盖头（execution_policy.h 别名族） | cudf-mars | ✅ 真机验证 |
| `rmm-cccl-decl-shim/` | CCCL 3.6 声明级兼容（#7/#9 同族） | 单头 shim | rmm-mars | ✅ 真机验证 |
| `cuda-bindings-standin/` | cuda.bindings 平台替身（运行时绑定） | Python 绑定替身层 | rmm-mars | ✅ 真机验证 |

## 各族速览

### cccl-transform-reduce/
hcCUB `DeviceReduce::TransformReduce` 缺失（vendor CUB 编码、限定名 phase-1 查找→
include 层 shim 不可达）的**等价实现手术包**：嵌套 transform iterator +
`DeviceReduce::Reduce`。唯一改动点 = `open_addressing_impl.cuh` 的 `size()` 成员函数
（全树仅 2 调用点，诊断「数满槽」面）。限制：`num_items` int → capacity>2^31 截断
（仅诊断计数面）。**应用**：`./apply_surgery.sh <cuco 源树> <输出树>` 物化手术树；
**验证**：`build_e2e.sh` / `run_e2e.sh`（真机 s2–s5 e2e，size() 数值闭环）。
详见包内 `README.md` 与 `SURGERY-README.md`。

### cccl-iota-diff/
htcc 拒 `__int128` 表达式（类型上下文 OK）→ CCCL `__get_wider_signed` 返回
`__int128_t` 致 `counting_iterator::difference_type` int128 → hc_cub for_each
`static_cast` 表达式被拒。**修复**：int128 分支回落 `long long`（与非 int128 平台分支
同构）。单行替换，`MARS-PATCH-IOTA-DIFF` marker 幂等。影响面仅 `__get_wider_signed`
（counting_iterator 差值推导专用），`_CCCL_HAS_INT128` 全局语义不动。
**应用**：`python3 patch_cccl_iota_diff.py <staged CCCL 树>/cuda/__fwd/iterator.h`。

### mars-compat-headers/
SDK hcThrust 将 CUDA 执行策略后端命名空间 `cuda_cub -> hc_cub`；cu-bridge 软链接
`<thrust/system/cuda/execution_policy.h>` 只定义 `thrust::hc_cub`，而 rmm/cudf/cuco/
kvikio 消费 NVIDIA 名 `thrust::cuda_cub::*`。本目录**置于 include 路径最前**覆盖该头：
引入 hc 后端并别名 NVIDIA 命名空间名，消费源码零改动。另含 cooperative_groups.h /
cub/ / format/ / nvJitLink.h / cccl_mars_builtins.h 兼容面。

### rmm-cccl-decl-shim/
`hpcc_cccl36_compat.h`——CCCL 3.6 声明级兼容 shim（staged CCCL 3.6 树的声明层补齐，
消费 rmm 级库的代际差）。

### cuda-bindings-standin/
`cuda.bindings`（driver/runtime Python 绑定）平台替身层——上游 cuda.bindings 在
Mars 平台的等价实现（rmm wheel 随附分发）。
