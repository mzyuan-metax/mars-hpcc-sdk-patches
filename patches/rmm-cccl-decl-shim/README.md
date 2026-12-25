# rmm-cccl-decl-shim —— CCCL 3.6 声明级兼容 shim

## 目标缺口

GAPS.md #7/#9 同族——staged CCCL 3.6 树的声明层补齐：消费 rmm 级库时，CCCL 3.6 引入的
声明（device_ref / memory_resource 相关等）在 SDK 代际树缺失，需声明级兼容 shim  bridging。

## 应用方法

```bash
# include 路径（与 mars-compat-headers 协同，置于消费项目 include 链）
-I<本目录>
```

单头 `hpcc_cccl36_compat.h`——声明级补齐（不改语义，仅补声明）。

## 验证记录

- **来源项目实证**：rmm-mars 真机构建——上游 pytest 123/0、双轨 23/23 PASS；
  CCCL 3.6 声明经 shim 补齐后 rmm 编译打通。
- 详见 rmm-mars 仓 `mars/docs/` 与 `mars-hpcc-rmm` 技能。

## 来源

rmm-mars（CCCL 3.6 声明级兼容）。
