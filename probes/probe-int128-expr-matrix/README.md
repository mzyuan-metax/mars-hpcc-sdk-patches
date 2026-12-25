# probe-int128-expr-matrix —— htcc `__int128` 表达式上下文定界矩阵

**对应缺口**：GAPS.md #7——htcc 设备端 `__int128`「类型上下文 OK / 表达式拒」。
来源：cuml-mars W-C1（iota-diff 墙）+ cudf-mars P11b/P12。

## 运行

```bash
bash build_matrix.sh   # 逐格独立编译（htcc vs g++ 对照）+ 设备路径格
```

## 真机取证（2026-12-25，HPCC SDK 环境，htcc + g++ 双对照）

| 格 | 上下文 | htcc | g++ |
|---|---|---|---|
| 1 | 类型上下文（声明/别名） | OK | OK |
| 2 | 运算（`+`） | OK | OK |
| 3 | `static_cast` 转换 | OK | OK |
| 4 | 迭代器差值推导（类型层） | OK | OK |
| 5 | 模板实例化 + `static_cast<size_type>`（W-C1 同构形态） | OK | OK |
| 设备格 | `__global__` kernel 内 int128（`.cu`） | OK* | n/a |

\* 设备格经 htcc 编译通过；是否完全走设备前端取决于 htcc 编译 flags（未显式
`--offload-arch`/HPCC target 时可能按 host 路径处理）——定论性设备路径测试需显式
设备目标 flags。

**诚实定界结论**：**孤立 int128 表达式（host 全格 + 设备格）在 htcc 下均编译通过——
最小复现不触发 W-C1 缺口**。缺口真实触发依赖**实际库头文件实例化链**：

- W-C1 确切上下文 = CCCL `counting_iterator<unsigned long>::difference_type`
  （经 `__get_wider_signed` 返回 `__int128_t`）→ `hc_cub::for_each`
  （`thrust/system/hc/detail/for_each.h:104`）的 `static_cast<size_type>(thrust::distance(...))`；
- 本探针的简化模板未重现该链——候选差异：CCCL 头文件的 pragma/attribute、
  `thrust::distance` 返回代理类型、SFINAE/实例化深度、或 hc_cub 头上下文特有交互。

**状态**：缺口**保留**（W-C1 为真机实证、iota-diff 补丁实测修复），但根因归属需修订——
**非「htcc 泛拒 int128 表达式」**，而是**特定库头文件实例化上下文**触发。iota-diff 补丁
（`__get_wider_signed` 回落 `long long`）仍是有效规避。

## 对回归门禁的影响

本探针**不能**作为 W-C1 的回归门禁（最小复现不触发 → 无「缺口消失」可检测）。W-C1 的
回归验证须用**实际 CCCL/hc_cub 上下文**（或 cuml 构建本身）。本探针价值 = 定界收窄
（排除「泛拒 int128」假设）+ 为根因深挖提供对照基线。

## 下一步（根因深挖路径）

- 取 cuml W-C1 原始失败 TU（pca.cu/tsvd.cu 实例化链）最小化复现，逐头剥离定位触发头；
- 或构造 CCCL `counting_iterator` + hc_cub `for_each` 真实头文件的最小实例化（非简化模板）；
- 定论后修订 GAPS #7 根因描述 + 评估 iota-diff 补丁是否可被上游修复取代。

## 版本口径

结论绑定验证时 SDK 版本；厂商平台级更新（新 SDK）后重跑再下结论。
