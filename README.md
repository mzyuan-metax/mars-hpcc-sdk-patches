# mars-hpcc-sdk-patches

Mars HTHPCC SDK 边界修复与补丁库：对 SDK 组件（htcc 编译器 / hcThrust / hcCUB /
hcTriton / hc_runtime）的已知缺口，沉淀**边界定界探针、等价手术、头文件级兼容补丁**。
**按 SDK 版本组织**——每个 SDK 版本一个目录，升级时新增版本目录，旧目录冻结。

## 定位

SDK 无源码可迭代，本仓不修 SDK 本体，只做三件事：

| 类 | 缺口性质 | 本仓动作 | 示例 |
|---|---|---|---|
| ① | 头文件级可修（模板库以头文件发行，如 hcThrust/hcCUB/CCCL） | 头文件补丁 + 幂等 apply 脚本 | TransformReduce 等价手术、CCCL iota-diff、mars-compat 覆盖头 |
| ② | 自研源码线可修（triton-mars / llvm-mars 树） | 探针定界 + 修复落各自源码树，本仓收指针与验证记录 | hcTriton codegen 缺口 |
| ③ | 硬件/内核/发行面（补丁仓修不了） | 诚实定界 + 门控配方，不产补丁 | cuFile/GDS 死路、FP8/FP4 硬件缺失 |

## 目录结构

```
patches/<SDK版本>/<补丁族>/    # 版本化补丁库：一族一目录，含 README + apply 脚本 + 验证记录
probes/<SDK版本>/              # 最小复现 / 边界定界探针（真卡取证 + 回归门）
recipes/                       # 等价实现与构建侧规避配方（跨版本通用）
GAPS.md                        # 平台缺口台账（跨版本，四态口径，与平台技能缺口队列互链）
```

## 使用

- 每个补丁族自带 `README`（目标缺口 / 应用方法 / 验证记录 / 来源项目）与 apply 脚本
  （幂等、marker 防重入）；版本索引见 `patches/<SDK版本>/README.md`。
- 探针协议：最小复现 → 边界定界矩阵 → 真卡取证 → 回归门禁（**缺口消失自动告警转支持**）。
- 缺口全貌与可修复性分类见 [GAPS.md](GAPS.md)。

## 红线与审计

- 全树过 `mars-hpcc-audit` 门禁（禁串 / GPU 型号 / README SDK 版本号 / 运维信息）；
- commit / release notes 零版本号；SDK 版本只由版本目录名与 AGENTS.md 承载；
- 一切补丁入仓前须真机验证（实证闸）；未验证猜想只能进 GAPS.md「待验证」区。

## Disclaimer / 免责声明

本仓库代码基于上游开源项目适配修改，仅供研究测试使用。运行产生的任何系统异常、GPU 硬件损坏、数据丢失等风险，均由使用者自行承担，仓库维护者不承担相关责任。使用即表示同意本声明。联系邮箱：labelnet@foxmail.com。

The code in this repository is adapted from upstream open-source projects for research and testing only. Users shall bear all risks including system exceptions, GPU hardware damage, data loss, etc. The maintainers are not liable for any damages. By using this code, you agree to this disclaimer. Contact: labelnet@foxmail.com.
