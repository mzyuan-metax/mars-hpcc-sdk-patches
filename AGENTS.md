# AGENTS.md

## 1. 仓库概述

- **定位**：Mars HTHPCC SDK 边界修复与补丁库（自研基础设施仓，非移植仓——无上游源码树）。
- **目标栈**：Mars HTHPCC；当前 SDK 版本线 **3.10.2.6**（真机 Mars GPU 实证环境）。
- **组织方式**：按 SDK 版本——`patches/<SDK版本>/<补丁族>/`；SDK 升级时新增版本目录，
  旧目录冻结（只修 bug 不新增；新版本缺口重新定界，旧结论不外推）。
- **与平台技能的关系**：缺口台账单一事实源在 `GAPS.md` 与 5 个平台技能「待验证 / 已知缺口」节
  （dev-cpp / dev-libraries / dev-frameworks / dev-overview / gpu-specs）；本仓收**资产**
  （补丁/探针/配方），技能收**结论**，双向互链。

## 2. 补丁组织规范（版本化）

1. 一族一目录：`patches/<SDK版本>/<族名>/`，目录内必含 `README.md`
   （目标缺口 / 应用方法 / 验证记录 / 来源项目与提交）；
2. apply 脚本**幂等 + marker 防重入**（沿用 `MARS-PATCH-*` marker 惯例，
   见 `cccl-iota-diff/patch_cccl_iota_diff.py`）；
3. 补丁只修「边界」：SDK 头文件覆盖 / 模板库 staged 补丁 / 构建侧门控——不改 SDK 二进制、
   不注入 SDK 安装树（apply 由消费项目构建系统接线）；
4. 跨版本通用的构建侧规避进 `recipes/`（不绑版本目录）。

## 3. 应用与验证流程（实证闸）

- 一切补丁入仓前**真机验证**：应用 → 编译 → 数值对拍 → 记录写入族 README「验证记录」节；
- 探针协议（`probes/<SDK版本>/README.md`）：最小复现 → 边界定界矩阵 → 真卡取证 →
  回归门禁——**缺口消失自动告警转支持**（flagtree `diag_transpose_gap.py` 先例）；
- 未验证猜想不得入 patches/，只能进 `GAPS.md` 待验证区。

## 4. 已知问题与规避

见 [GAPS.md](GAPS.md)（13 项缺口台账）与各族 README。高频规避：

- htcc `__int128` 表达式 → `recipes/cccl-int128-workaround.md`（三层规避）；
- htcc visibility 传播 → `recipes/htcc-visibility-preset-fix.md`（preset default）；
- hcCUB TransformReduce → `patches/3.10.2.6/cccl-transform-reduce/`（等价手术包）。

## 5. 红线与审计

- 推送前 `mars-hpcc-audit` 全树门禁：禁串（子串级）/ X 系 GPU 型号全树零出现 /
  README 零 SDK 版本号 / 零运维信息（IP/凭据/内网路径）；
- commit message 与 release notes 零版本号；SDK 版本由版本目录名与本文件承载；
- 架构编号（htcore*）仅限补丁/构建文件（技术口径），README/commit/notes 禁；
- 双仓提交：GitHub（全量规范）+ Gitee 镜像（只代码/tag/Release）；Projects 回写仅 GitHub。

## 6. 相关技能

`mars-hpcc-github`（总规范）· `mars-hpcc-dev-cpp` / `dev-libraries` / `dev-frameworks` /
`dev-overview` / `gpu-specs`（缺口台账互链）· `mars-hpcc-offline-build`（真机验证流程）·
`mars-hpcc-audit`（门禁）

## 免责声明

见根 README 置底固定文案。
