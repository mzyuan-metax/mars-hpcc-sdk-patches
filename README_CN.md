# mars-hpcc-sdk-patches

[English](README.md)

## 1. 概述

Mars HTHPCC SDK 边界修复补丁库：针对 SDK 组件（htcc 编译器 / hcThrust / hcCUB /
hcTriton / hc_runtime）的已知缺口，提供最小复现探针、等价手术与头文件级兼容补丁。
SDK 以二进制发行、无源码可迭代——本仓不改 SDK 本体，而是**围绕缺口开发模块支持**
（头文件覆盖 / 模板库 staged 补丁 / 构建侧门控），并沉淀黑盒边界定界证据。

开发在 `main` 进行；补丁真机验证完成后冻结到 SDK 版本分支（`sdk-<版本>`）+ 同名
tag + Release。厂商平台级更新（新 SDK）触发探针套件重跑——旧结论不自动外推。

### 版本

sdk-patches 有**独立版本号**（`0.x.0`，`VERSION` 文件），与 SDK 版本解耦。每次发布将
补丁版本与 SDK 版本配对；`.run` 名编码两者（`mars-hpcc-sdk-patches-0.x.0-hpcc<SDK>-x86_64.run`）。

| 引用 | 类型 | 说明 |
|---|---|---|
| `main` | 开发线 | 补丁族平铺；探针 + 配方 |
| `sdk-<版本>` | SDK 集成线 | 每个验证过的 SDK 线一个；接收合并的发布（当前 `sdk-3.10.2.6`） |
| `v0.x.0` | 发布 tag | 每轮验证过的补丁集；消费方面向引用（当前 `v0.2.0`） |

## 2. 特性

**补丁族（6 个，入仓时均已真机验证）：**

- `cccl-transform-reduce` —— hcCUB `DeviceReduce::TransformReduce` 代际缺口的
  等价手术包（嵌套 transform iterator + `Reduce`；真卡 e2e 闭环）；
- `cccl-iota-diff` —— htcc `__int128` 表达式缺口的 staged CCCL 单行补丁
  （`counting_iterator::difference_type` 回落）；
- `mars-compat-headers` —— include 路径最前覆盖头，把 hc 执行策略后端别名到
  NVIDIA 命名空间名（消费源码零改动）；另含 `<cuda/cmath>` libcu++ 伞头，转发 SDK
  htcc 兼容 `<cuda/std/cmath>` 并供 `cuda::ceil_div`（GAPS #14）；
- `rmm-cccl-decl-shim` —— CCCL 3.6 声明级兼容 shim；
- `cuda-bindings-standin` —— `cuda.bindings` driver/runtime 平台替身层；
- `nvjitlink-shim` —— libnvJitLink 缺失（GAPS #24）的 PTX/cubin JIT 链接
  shim：静态符号映射 + 安装接线（marker 幂等防重入）+ 统一声明面桩头 +
  消费方接入指南；真卡 e2e PASS ×2（LTOIR 输入路径为诚实死路，门控）。

**探针**：边界定界探针带回归门禁——缺口消失自动告警「转支持」（xfail 跟踪先例）。

**配方（8 个）**：跨版本构建侧规避——htcc visibility preset 修复、int128 三层规避、
bf16 `tl.sum` fp32 累加、FP8/FP4 诚实硬件门控、PTX→ROCm C++ 替代策略、
`__grid_constant__` 空宏关键字规避（GAPS #15）、warp-64 cooperative_groups
shuffle 重写（GAPS #23）、htkw 队列块 teardown 争用门控（GAPS #25/#26）。

**分发**：每个验证过的补丁集打包为自解压 `.run` 安装包，文件落位 **`/opt/hpcc-patches`**，
环境经 `/etc/profile.d/hpcc-patches.sh` 受管标记块接线（见 §5）。

**不在范围（诚实死路，仅门控）**：cuFile/GDS 存储直读（厂商内核模块不可移植）、
FP8/FP4 硬件执行单元（仅软件语义路径）、hcFaiss SDK 发行渠道（厂商包与我们适配的
CPU 路线版本均已存在；渠道确认另行跟踪）。

## 3. 功能

- 消费项目构建系统接线补丁族（幂等、marker 防重入；不改 SDK 安装树）；
- 新缺口定界：最小复现 → 边界矩阵 → 真卡取证 → 回归探针；
- [GAPS.md](GAPS.md) 缺口台账（四态口径：支持 / 不支持含原因 / 初判不支持 /
  转支持），与平台技能「待验证 / 已知缺口」队列互链；
- 缺口台账：26 项，按可修复性三分类——头文件级可修 / 自研源码线可修 /
  死路诚实门控（见 [GAPS.md](GAPS.md)）。

## 4. 提示词

```text
阅读 GAPS.md 与 patches/README.md。把补丁族 <family> 应用到消费项目的 staged 依赖树，
在真机上跑对应验证脚本，结果记入族 README 的验证记录节。
遵守 GPU 测试周期闭环纪律（部署→占用→测试→释放）。
```

完整约定：[AGENTS.md](AGENTS.md)。

## 5. 编译与安装

本仓不在树内产二进制；产物经打包生成，应用方式分单族接线与安装包两种。

**应用单个补丁族**（幂等、marker 防重入；不改 SDK 安装树）：

```bash
# TransformReduce 等价手术（物化补丁源树）
./patches/cccl-transform-reduce/apply_surgery.sh <依赖源码树> <输出树>

# staged CCCL int128 补丁（幂等、marker 防重入）
python3 patches/cccl-iota-diff/patch_cccl_iota_diff.py <staged-cccl树>/cuda/__fwd/iterator.h
```

各族详细步骤：`patches/README.md`。

**打包 `.run` 安装包**（在已验证的 `sdk-<版本>` 分支上；`VERSION` 与 `SDK_VERSION`
为 fail-fast 输入——含占位标识拒绝打包）：

```bash
SDK_VERSION=<SDK_VERSION> bash scripts/pack.sh
# → dist/mars-hpcc-sdk-patches-<VERSION>-hpcc<SDK_VERSION>-x86_64.run（+ .sha256）
```

**安装 / 卸载**（安装根 `/opt/hpcc-patches`；环境经 `/etc/profile.d/hpcc-patches.sh`
受管标记块接线——不动 `~/.bashrc`；卸载以清单驱动、无残留）：

```bash
sudo bash mars-hpcc-sdk-patches-<VERSION>-hpcc<SDK_VERSION>-x86_64.run   # 安装
source /etc/profile.d/hpcc-patches.sh                                    # 激活环境
sudo /opt/hpcc-patches/uninstall.sh                                      # 纯净卸载
```

安装包内 `env.sh` 导出 `HPCC_PATCHES_HOME=/opt/hpcc-patches`，并把
`$HPCC_PATCHES_HOME/include` 前置到 `CPLUS_INCLUDE_PATH`/`CPATH`、
`$HPCC_PATCHES_HOME/standin` 前置到 `PYTHONPATH`——消费项目源码零改动即拿到兼容头
与替身层。

### 目录结构

仓库布局（权威源；`dist/` 为打包产物，不入库）：

```text
mars-hpcc-sdk-patches/
├── patches/            # 补丁族（一族一目录，各含 README.md）
│   ├── cccl-iota-diff/         # staged CCCL __int128 补丁（GAPS #7）
│   ├── cccl-transform-reduce/  # hcCUB TransformReduce 等价手术（GAPS #10）
│   ├── cuda-bindings-standin/  # cuda.bindings 平台替身
│   ├── nvjitlink-shim/         # PTX/cubin JIT 链接 shim（GAPS #24）
│   ├── mars-compat-headers/    # hc 执行策略别名 + <cuda/cmath>（GAPS #14）
│   └── rmm-cccl-decl-shim/     # CCCL 3.6 声明 shim
├── recipes/            # 跨版本构建侧规避（markdown，无代码）
├── probes/             # 边界定界探针 + 回归门禁
├── include/            # 安装态兼容头（镜像到 /opt/hpcc-patches/include）
├── standin/            # 安装态平台替身（→ PYTHONPATH）
├── scripts/
│   ├── pack.sh         # .run 打包器（VERSION + SDK_VERSION fail-fast）
│   └── templates/      # install.sh / uninstall.sh / preflight.sh / env.sh
├── GAPS.md             # 四态缺口台账（与平台技能互链）
├── AGENTS.md           # 维护约定
└── VERSION             # 补丁包版本（如 0.3.0）
```

安装态布局 `/opt/hpcc-patches`（payload + 安装器生成文件）：

```text
/opt/hpcc-patches/
├── include/            # 兼容头（→ CPLUS_INCLUDE_PATH / CPATH）
├── standin/            # 平台替身（→ PYTHONPATH）
├── patches/  recipes/  probes/   # 源资产（供单族应用 / 参考）
├── install-manifest.txt          # 生成；卸载逐行据此处理
├── uninstall.sh  preflight.sh  env.sh
└── ...
```

## 6. 验证

```bash
# 手术包真卡 e2e（排队感知 runner 脚本）
TREE=<输出树> ./patches/cccl-transform-reduce/build_e2e.sh all
./patches/cccl-transform-reduce/run_e2e.sh all

# 回归探针：缺口在位检查（缺口消失自动告警转支持）
python3 probes/probe-tltrans-store/diag_transpose_gap.py

# 释放纪律：ht-smi | tail -12  →  no process found
```

## 7. 运行（Demo）

消费项目把 `mars-compat-headers` 置于 include 路径最前，NVIDIA 名执行策略即解析到
hc 后端，源码零改动：

```bash
# 示例：依赖构建带兼容覆盖头
export CPLUS_INCLUDE_PATH="$REPO/patches/mars-compat-headers:$CPLUS_INCLUDE_PATH"
# 之后正常构建消费项目（htcc 工具链）
```

## 8. Requirements

- **硬件**：Mars GPU。
- **软件**：HTHPCC SDK ≥ 3.10.2.6；htcc 工具链在 `PATH`；补丁脚本需 Python 3。
- **验证环境**：air-gapped 真卡机（GPU 测试周期闭环纪律适用：部署→占用→测试→释放）。

## 9. Release 情况

发布为**增量式**：一轮验证过的补丁集 bump `VERSION`、打包 `.run`、打 tag `v0.x.0`
（消费方面向引用）。每次发布合并到当前 `sdk-<版本>` 分支与 `main`。消费方直接按补丁
版本引用（「install hpcc-sdk-patches 0.x.0」），无需等 SDK 分支整体发布。

| Tag | 补丁包 | SDK | 资产 |
|---|---|---|---|
| `v0.2.0` | 0.2.0 | 3.10.2.6 | `mars-hpcc-sdk-patches-0.2.0-hpcc3.10.2.6-x86_64.run` + `.sha256`（GitHub + Gitee） |
| `v0.3.0` | 0.3.0 | 3.10.2.6 | `mars-hpcc-sdk-patches-0.3.0-hpcc3.10.2.6-x86_64.run` + `.sha256`（GitHub + Gitee） |

## 免责声明

本仓库代码基于上游开源项目适配修改，仅供研究测试使用。运行产生的任何系统异常、GPU 硬件损坏、数据丢失等风险，均由使用者自行承担，仓库维护者不承担相关责任。使用即表示同意本声明。联系邮箱：labelnet@foxmail.com。

The code in this repository is adapted from upstream open-source projects for research and testing only. Users shall bear all risks including system exceptions, GPU hardware damage, data loss, etc. The maintainers are not liable for any damages. By using this code, you agree to this disclaimer. Contact: labelnet@foxmail.com.
