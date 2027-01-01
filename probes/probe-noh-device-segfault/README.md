# probe-noh-device-segfault — 无可见设备时 hctlassExHandleCreate 段错误最小复现

> 对应缺口：GAPS.md #26。
> 来源：vllm-mars issue #4 证据包 `bench-nogpu-segfault.log`（移交附带缺陷）——
> 无可见设备时 `hctlassExHandleCreate` 应优雅失败（返回错误码）而非段错误。

## 现象（移交定界）

vllm bench 客户端在无可见设备环境（镜像内、设备不可见）import 链触发：

```
[07:42:40.026][HCTLASSEX][E]utils.cpp:10 : [operator()]get device failed, ret=no HPCC-capable device is detected
!!!!!!! Segfault encountered !!!!!!!
  File "<unknown>", line 0, in ModuleManager::ModuleManager()
  File "<unknown>", line 0, in GetModule()
  File "<unknown>", line 0, in hctlassExHandleCreate
  ...（pybind11 构造链）
```

栈定界：`hctlassExHandleCreate → GetModule() → ModuleManager::ModuleManager()` →
段错误。设备获取失败被记录后，ModuleManager 构造路径**未检查失败即解引用**
（空设备上下文/句柄）。符号佐证：`libhctlassEx.so` 导出 `hctlassExHandleCreate`
（+0x107afb0）与 `ModuleManager::ModuleManager()`（+0x107bf70）相邻符号区。

## 最小复现（剥离 vllm/pybind/torch）

`src/hctlassex_no_device.cpp`：20 行 C++，直接调公开 SDK 头
`hctlassEx/hctlassEx.h:204` 的 `hctlassExHandleCreate(&handle)`。

设备隐藏开关（真机实证矩阵，2026-12-28）：

| 环境变量 | 设备可见性 | 结果 |
|---|---|---|
| `HPCC_VISIBLE_DEVICES=""` | **隐藏生效** | `get device failed, ret=no HPCC-capable device is detected`（utils.cpp:10 同签名）→ **SIGSEGV（rc=139，core dump）** ← 复现 |
| `HC_VISIBLE_DEVICES=""` | 不生效（hctlassEx 枚举不读该变量） | 设备可见 → 正常（但见姊妹探针：teardown 期 type:21 争用） |
| `CUDA_VISIBLE_DEVICES=""` | 不生效 | 设备可见 → 正常退出 |
| `HIP_VISIBLE_DEVICES=""` | 不生效 | 设备可见 → 正常退出 |

即：**hctlassEx 设备枚举只认 `HPCC_VISIBLE_DEVICES`**；置空即触发缺陷路径。

## 运行（真机）

```bash
bash scripts/build.sh        # g++ 直编（host-only），bin/hctlassex_no_device
bash scripts/run_probe.sh    # 态 A（HPCC_VISIBLE_DEVICES="" 复现）+ 态 B（设备可见对照）
bash scripts/try_variants.sh # 环境变量变体矩阵（HC/CUDA/HIP/HPCC_VISIBLE_DEVICES）
```

注意：`hctlassEx.h` 非自足头（缺 `<cstdint>`/`hcStream_t` 前置声明，g++ 直编报错）
——消费侧须先引 `hc_runtime.h` 伞头（探针源码已注记；附带观察点，登记 GAPS #26 附注）。

## 真机结果（2026-12-28，SDK 3.10.2.6）

原始输出 `evidence/real-run/`：

- `variant-HPCC_VISIBLE_DEVICES-*.log`：`get device failed` → `timeout: the monitored
  command dumped core` → **rc=139（SIGSEGV）复现确证**；
- `variant-CUDA_VISIBLE_DEVICES-*.log`：设备可见对照——handle 创建/销毁成功、
  main 返回后 teardown 期出现 type:21 重试 ×3 后
  `queues.c:858 Retried ... succeed` → rc=0（姊妹探针争用证据，非本格主题）；
- `A-nogpu-*.log`：首轮复现（HC_VISIBLE_DEVICES 变体，设备可见 → teardown type:21
  重试 ×15 后被外部 SIGKILL——完整争用证据移姊妹探针）。

## 定界结论

- **触发条件**：设备枚举失败（无 HPCC-capable device / `HPCC_VISIBLE_DEVICES` 置空）
  时调 `hctlassExHandleCreate`；
- **缺陷位置**：`libhctlassEx.so` 内 `GetModule()/ModuleManager` 构造路径对设备
  获取失败**无错误检查即解引用**——厂商二进制，无源码可修；
- **分类**：③（SDK/驱动发行面）——消费侧只能门控规避（recipes/），不能补丁修复；
- **影响面**：任何无设备/设备隐藏环境 import 或使用 hctlassEx 的路径
  （vllm-mars bench 客户端、CPU-only 部署、容器未挂设备节点）；
  优雅失败本应为 `HCTLASS_EX_STATUS_*` 错误码（枚举面已有
  `HCTLASS_EX_STATUS_NOT_SUPPORTED=5` 等语义位）。
- **规避（供 recipes/）**：消费侧在 import/调用 hctlassEx 前做设备可见性预检
  （ht-smi/枚举 API/`HPCC_VISIBLE_DEVICES` 语义），无设备即优雅降级（禁用相关
  特性路径），不得让构造路径裸奔。

## 回归门禁口径

修复判据（厂商侧）：`HPCC_VISIBLE_DEVICES="" ./hctlassex_no_device` 返回非零状态码
且无 core。SDK 升级后复跑 `run_probe.sh`；若返回错误码 → **转支持告警**，
同步 GAPS.md 与平台技能台账。
