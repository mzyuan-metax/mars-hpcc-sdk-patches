[English](README.md)

# mars-hpcc-sdk-patches

# 1. 概述

Mars HTHPCC SDK 边界修复补丁库：针对 SDK 组件（htcc 编译器 / hcThrust / hcCUB /
hcTriton / hc_runtime）的已知缺口，提供最小复现探针、等价手术与头文件级兼容补丁。
SDK 以二进制发行、无源码可迭代——本仓不改 SDK 本体，而是**围绕缺口开发模块支持**
（头文件覆盖 / 模板库 staged 补丁 / 构建侧门控），并沉淀黑盒边界定界证据。

开发在 `main` 进行；补丁真机验证完成后冻结到 SDK 版本分支（`sdk-<版本>`）+ 同名
tag + Release。厂商平台级更新（新 SDK）触发探针套件重跑——旧结论不自动外推。

## 版本

| 分支 | 状态 | 说明 |
|---|---|---|
| `main` | 🔄 开发线 | 补丁族平铺；探针 + 配方；验证完成后切版本 |
| `sdk-<版本>` | 规划中 | 真机验证后切出；冻结；每个验证过的 SDK 版本线一个 |

# 2. 特性

**补丁族（5 个，入仓时均已真机验证）：**

- `cccl-transform-reduce` —— hcCUB `DeviceReduce::TransformReduce` 代际缺口的
  等价手术包（嵌套 transform iterator + `Reduce`；真卡 e2e 闭环）；
- `cccl-iota-diff` —— htcc `__int128` 表达式缺口的 staged CCCL 单行补丁
  （`counting_iterator::difference_type` 回落）；
- `mars-compat-headers` —— include 路径最前覆盖头，把 hc 执行策略后端别名到
  NVIDIA 命名空间名（消费源码零改动）；
- `rmm-cccl-decl-shim` —— CCCL 3.6 声明级兼容 shim；
- `cuda-bindings-standin` —— `cuda.bindings` driver/runtime 平台替身层。

**探针**：边界定界探针带回归门禁——缺口消失自动告警「转支持」（xfail 跟踪先例）。

**配方**：跨版本构建侧规避（htcc visibility preset 修复、int128 三层规避、
bf16 `tl.sum` fp32 累加、FP8/FP4 诚实硬件门控）。

**不在范围（诚实死路，仅门控）**：cuFile/GDS 存储直读（厂商内核模块不可移植）、
FP8/FP4 硬件执行单元（仅软件语义路径）、hcFaiss SDK 发行渠道（厂商包与我们适配的
CPU 路线版本均已存在；渠道确认另行跟踪）。

# 3. 功能

- 消费项目构建系统接线补丁族（幂等、marker 防重入；不改 SDK 安装树）；
- 新缺口定界：最小复现 → 边界矩阵 → 真卡取证 → 回归探针；
- [GAPS.md](GAPS.md) 缺口台账（四态口径：支持 / 不支持含原因 / 初判不支持 /
  转支持），与平台技能「待验证 / 已知缺口」队列互链；
- 入册缺口盘点：13 项台账，按可修复性三分类——头文件级可修 / 自研源码线可修 /
  死路诚实门控。

# 4. 提示词

```text
阅读 GAPS.md 与 patches/README.md。把补丁族 <family> 应用到消费项目的 staged 依赖树，
在真机上跑对应验证脚本，结果记入族 README 的验证记录节。
遵守 GPU 测试周期闭环纪律（部署→占用→测试→释放）。
```

完整约定：[AGENTS.md](AGENTS.md)。

# 5. 编译

本仓不产二进制；「编译」= 消费项目应用补丁族：

```bash
# TransformReduce 等价手术（物化补丁源树）
./patches/cccl-transform-reduce/apply_surgery.sh <依赖源码树> <输出树>

# staged CCCL int128 补丁（幂等、marker 防重入）
python3 patches/cccl-iota-diff/patch_cccl_iota_diff.py <staged-cccl树>/cuda/__fwd/iterator.h
```

各族详细步骤：`patches/README.md`。

# 6. 验证

```bash
# 手术包真卡 e2e（排队感知 runner 脚本）
TREE=<输出树> ./patches/cccl-transform-reduce/build_e2e.sh all
./patches/cccl-transform-reduce/run_e2e.sh all

# 回归探针：缺口在位检查（缺口消失自动告警转支持）
python3 probes/probe-tltrans-store/diag_transpose_gap.py

# 释放纪律：ht-smi | tail -12  →  no process found
```

# 7. 运行（Demo）

消费项目把 `mars-compat-headers` 置于 include 路径最前，NVIDIA 名执行策略即解析到
hc 后端，源码零改动：

```bash
# 示例：依赖构建带兼容覆盖头
export CPLUS_INCLUDE_PATH="$REPO/patches/mars-compat-headers:$CPLUS_INCLUDE_PATH"
# 之后正常构建消费项目（htcc 工具链）
```

# 8. Requirements

- **硬件**：Mars GPU。
- **软件**：HTHPCC SDK ≥ 3.10.2.6；htcc 工具链在 `PATH`；补丁脚本需 Python 3。
- **验证环境**：air-gapped 真卡机（GPU 测试周期闭环纪律适用：部署→占用→测试→释放）。

# 9. Release 情况

`main` 为开发线，暂无 Release。补丁真机验证完成后冻结到 `sdk-<版本>` 分支 + 同名
tag + Release（命名约定见 AGENTS.md §2）。

# 免责声明

本仓库代码基于上游开源项目适配修改，仅供研究测试使用。运行产生的任何系统异常、GPU 硬件损坏、数据丢失等风险，均由使用者自行承担，仓库维护者不承担相关责任。使用即表示同意本声明。联系邮箱：labelnet@foxmail.com。

The code in this repository is adapted from upstream open-source projects for research and testing only. Users shall bear all risks including system exceptions, GPU hardware damage, data loss, etc. The maintainers are not liable for any damages. By using this code, you agree to this disclaimer. Contact: labelnet@foxmail.com.
