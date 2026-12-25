# probe-visibility-propagation —— htcc namespace-visibility 传播缺口探针

**对应缺口**：GAPS.md #8——htcc 不传播 `CXX/CUDA_VISIBILITY_PRESET hidden` + namespace
导出宏（g++ 传播 DEFAULT、htcc 不传播 → 定义落成 HIDDEN，下游 cimport/跨 TU 未定义）。
来源：cudf-mars P86（pylibcudf 加载期墙，导出符号 2057→3826）+ cuml-mars W-C5。

## 运行

```bash
bash build_compare.sh   # 同一源码 g++ vs htcc 编译，对比 nm -D 导出符号
```

## 真机取证（2026-12-25，HPCC SDK 环境）

| 编译器 | `-fvisibility=hidden` 下 `probe_exported_*` 导出数 | 结论 |
|---|---|---|
| g++（基线） | 2（`T` DEFAULT） | 传播正确 |
| htcc | **2（`T` DEFAULT）** | **本最小复现未重现缺口** |

**诚实定界结论**：host-only 最小复现（`-fvisibility=hidden` + 单一
`__attribute__((visibility("default")))` 导出宏）**未重现** cudf P86 缺口——htcc 在该
形态下正确传播 visibility。**缺口真实触发条件比本复现更具体**，候选差异（待深挖）：

1. **CUDA 编译路径**：P86 发生在 `.cu` / CUDA target 经 htcc 设备编译链，而非 host-only
   `.cpp`——device 编译前端的 visibility 处理可能不同；
2. **CMake target 级组合**：`CXX_VISIBILITY_PRESET` + `CUDA_VISIBILITY_PRESET` 同时 hidden、
   `-fvisibility-inlines-hidden`、或 LTO/PIC 交互；
3. **导出宏真实形态**：`CUDF_EXPORT` 可能是复合宏（条件展开 / `__declspec` 分支），
   非单一 visibility attribute。

**状态**：缺口**保留**（P86/W-C5 为真机实证事实），但本探针界定「host-only 单 attribute
形态不触发」——转支持判定须以 CUDA 路径或 P86 原始 CMake 组合复现为准，不得据本探针
单侧结论关闭缺口。

## 下一步（转支持/根因深挖路径）

- 扩展探针至 CUDA 路径：加一个 `.cu` target（最小 device kernel + host 导出函数），
  经 htcc CUDA 编译链编译，对比 `nm -D`；
- 或取 cudf P86 原始 CMake target 配置最小化复现（保留 VISIBILITY_PRESET + CUDF_EXPORT
  宏结构，剥离其余依赖）；
- 复现成立 → 验证 `recipes/htcc-visibility-preset-fix.md`（preset default）修复有效 →
  GAPS.md #8 转支持；不成立 → 修订缺口描述（触发面收窄至 CUDA 路径）。

## 版本口径

结论绑定验证时 SDK 版本；厂商平台级更新（新 SDK）后重跑再下结论。
