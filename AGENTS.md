# AGENTS.md

## 1. 仓库概述

- **定位**：Mars HTHPCC SDK 边界修复与补丁库（自研基础设施仓，非移植仓——无上游源码树）。
- **目标栈**：Mars HTHPCC；当前 SDK 版本线 **3.10.2.6**（真机 Mars GPU 实证环境）。
- **组织方式**：**main 开发线，目录不带 SDK 版本**（`patches/<补丁族>/` 平铺）——
  版本维度由 git 承载：补丁真机验证完成后切 **SDK 版本分支**（`sdk-<SDK版本>`）+
  同名 tag + Release；版本分支冻结（只修 bug 不新增）。厂商平台级更新（新 SDK）后
  探针套件重跑、缺口重新定界，旧结论不自动外推。
- **与平台技能的关系**：缺口台账单一事实源在 `GAPS.md` 与 5 个平台技能「待验证 / 已知缺口」节
  （dev-cpp / dev-libraries / dev-frameworks / dev-overview / gpu-specs）；本仓收**资产**
  （补丁/探针/配方），技能收**结论**，双向互链。
- **安装约定（用户约定）**：补丁编译安装目录 **`/opt/hpcc-patches`**——项目使用此路径；
  封装 `.run` 发布（`scripts/pack.sh`，`SDK_VERSION` 注入、fail-fast、占位标识门禁）、
  内置 `uninstall.sh` 纯净卸载（manifest + `/etc/profile.d/hpcc-patches.sh` 标记块）、
  `preflight.sh` 驱动/SDK 前置检查；安装态布局 `include/`（兼容头）+ `standin/`
  （cuda.bindings 替身）+ `env.sh`。约定全文：`mars-hpcc-dev-overview`
  `references/binary-package-install.md`。
- **dsh 共享副本**：`mars-hpcc-agents/dsh/mars-hpcc-sdk-patches/`（会话直接读写；
  与权威源双写，以本仓为准）。

## 2. 补丁组织规范与版本切割流程

1. 一族一目录：`patches/<族名>/`（main 开发线平铺），目录内必含 `README.md`
   （目标缺口 / 应用方法 / 验证记录 / 来源项目与提交）；
2. apply 脚本**幂等 + marker 防重入**（沿用 `MARS-PATCH-*` marker 惯例，
   见 `cccl-iota-diff/patch_cccl_iota_diff.py`）；
3. 补丁只修「边界」：SDK 头文件覆盖 / 模板库 staged 补丁 / 构建侧门控——不改 SDK 二进制、
   不注入 SDK 安装树（apply 由消费项目构建系统接线）；
4. 跨版本通用的构建侧规避进 `recipes/`（不绑版本目录）。

**版本切割流程（验证完成 → 发布）**：

1. 前置：族内补丁全部真机验证通过（验证记录入族 README）+ 探针套件在目标 SDK 上重跑；
2. 从 main 切 `sdk-<SDK版本>` 分支（如 `sdk-3.10.2.6`）+ 同名 tag（tag 是版本允许出现处）；
3. Release：标题 = tag 名；正文 ≤3 句、零版本号、零厂商标识；
4. 版本分支冻结：只修 bug 不新增补丁族；main 继续开发下一版本线；
5. 产物命名卫生：tag/Release 不含 `none/empty/tbd` 等占位标识（§3 门禁 `--names`）。

## 3. 应用与验证流程（实证闸）

- 一切补丁入仓前**真机验证**：应用 → 编译 → 数值对拍 → 记录写入族 README「验证记录」节；
- 探针协议（`probes/README.md`）：最小复现 → 边界定界矩阵 → 真卡取证 →
  回归门禁——**缺口消失自动告警转支持**（flagtree `diag_transpose_gap.py` 先例）；
- 未验证猜想不得入 patches/，只能进 `GAPS.md` 待验证区。

## 4. 已知问题与规避

见 [GAPS.md](GAPS.md)（13 项缺口台账）与各族 README。高频规避：

- htcc `__int128` 表达式 → `recipes/cccl-int128-workaround.md`（三层规避）；
- htcc visibility 传播 → `recipes/htcc-visibility-preset-fix.md`（preset default）；
- hcCUB TransformReduce → `patches/cccl-transform-reduce/`（等价手术包）。

## 5. 红线与审计

- 推送前 `mars-hpcc-audit` 全树门禁：禁串（子串级）/ X 系 GPU 型号全树零出现 /
  README 零 SDK 版本号 / 零运维信息（IP/凭据/内网路径）；
- commit message 与 release notes 零版本号；SDK 版本由版本分支/tag 与本文件承载；
- 架构编号（htcore*）仅限补丁/构建文件（技术口径），README/commit/notes 禁；
- 双仓提交：GitHub（全量规范）+ Gitee 镜像（只代码/tag/Release）；Projects 回写仅 GitHub。

## 6. 相关技能

`mars-hpcc-github`（总规范）· `mars-hpcc-dev-cpp` / `dev-libraries` / `dev-frameworks` /
`dev-overview` / `gpu-specs`（缺口台账互链）· `mars-hpcc-offline-build`（真机验证流程）·
`mars-hpcc-audit`（门禁）

## 免责声明

见根 README 置底固定文案。
