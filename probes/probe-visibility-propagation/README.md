# probe-visibility-propagation —— htcc namespace-visibility 传播缺口探针

**对应缺口**：GAPS.md #8——htcc 不传播 `CXX/CUDA_VISIBILITY_PRESET hidden` + namespace
导出宏（g++ 传播 DEFAULT、htcc 不传播 → 定义落成 HIDDEN，下游 cimport/跨 TU 未定义）。
来源：cudf-mars P86（pylibcudf 加载期墙，导出符号 2057→3826）+ cuml-mars W-C5。

## 运行

```bash
bash build_compare.sh   # 同一源码 g++ vs htcc 编译，对比 nm -D 导出符号
```

## 真机取证（2026-12-25，HPCC SDK 环境）

| 格 | 上下文 | htcc | g++ |
|---|---|---|---|
| host 格 | `-fvisibility=hidden` + 单一 `visibility("default")` 导出宏（host-only `.so`） | **2 符号导出（`T`）** | 2 符号导出 |
| CUDA 路径格 | `.cu`（含 `__global__` kernel）经 htcc + `-fvisibility=hidden -shared` | **导出符号可见（1 个）** | n/a |

**诚实定界结论**：**host-only 与最小 CUDA 路径复现均不触发缺口**——htcc 在两路径下都正确
传播 visibility（导出符号 `T` 可见）。cudf P86 缺口**未重现**。P86 真实触发器比最小复现更
具体，候选差异（待深挖）：

1. **cudf CMake 双 preset 组合**：`CXX_VISIBILITY_PRESET hidden` + `CUDA_VISIBILITY_PRESET
   hidden` 同时设置（本探针仅单 `-fvisibility=hidden`）；
2. **CUDF_EXPORT 宏真实结构**：复合宏（条件展开 / namespace 宏嵌套），非单一 visibility attribute；
3. **cudf 构建上下文**：LTO / PIC / 特定 target 属性交互。

**状态**：缺口**保留**（P86/W-C5 为真机实证事实：导出符号 2057→3826），但 host + 最小 CUDA
路径均不触发——根因收窄至 **cudf 特定 CMake 配置**；`recipes/htcc-visibility-preset-fix.md`
（preset default）仍是有效规避。**转支持判定须以 P86 原始 CMake target 配置复现为准**，
不得据本探针单侧结论关闭缺口。

## 下一步（转支持/根因深挖路径）

- ~~扩展探针至 CUDA 路径~~（**已完成**：最小 `.cu` 格亦正确传播——CUDA 路径非触发器）；
- 取 cudf P86 原始 CMake target 配置最小化复现（保留 CXX+CUDA 双 VISIBILITY_PRESET +
  CUDF_EXPORT 宏结构，剥离其余依赖）——这是剩余的唯一候选触发面；
- 复现成立 → 验证 `recipes/htcc-visibility-preset-fix.md`（preset default）修复有效 →
  GAPS.md #8 转支持；不成立 → 修订缺口描述（触发面收窄至 CMake 双 preset / 宏结构）。

## 版本口径

结论绑定验证时 SDK 版本；厂商平台级更新（新 SDK）后重跑再下结论。
