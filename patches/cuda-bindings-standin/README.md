# cuda-bindings-standin —— cuda.bindings 平台替身层

## 目标缺口

运行时绑定替身——上游 `cuda.bindings`（driver/runtime Python 绑定）在 Mars 平台的等价
实现。消费 rmm 级库的 Python 绑定路径经此替身解析到 hpcc 运行时（libcuda.so.1 外观 /
CU_GET_PROC_ADDRESS_SUCCESS 平台值等，见 rmm-mars 技能）。

## 应用方法

```bash
# PYTHONPATH（安装态 /opt/hpcc-patches/standin，由 env.sh/profile.d 注入）
export PYTHONPATH="<本目录>:${PYTHONPATH}"
```

`cuda/bindings/` 包：driver.py / runtime.py / cyruntime.pxd 等——替身层对齐上游 API 契约。

## 验证记录

- **来源项目实证**：rmm-mars 真机——cuda.bindings 替身随 rmm wheel 分发，rmm Python 绑定
  路径经替身解析到 hpcc 运行时；上游 pytest 123/0、双轨 23/23。
- 详见 rmm-mars 仓 `mars/docs/` 与 `mars-hpcc-rmm` 技能。

## 来源

rmm-mars（cuda.bindings 平台替身层）。
