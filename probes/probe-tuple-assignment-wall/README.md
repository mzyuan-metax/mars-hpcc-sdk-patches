# probe-tuple-assignment-wall —— hcThrust↔cuda::std::tuple 代际墙探针

**对应缺口**：GAPS.md #9——hcThrust↔`cuda::std::tuple` 代际二体性（赋值族 member
operator= / iterator_traits / 消费链结构性不可 shim）。来源：cugraph 87/191 TU 定界
（W-GV/W-SORTZIP）+ cudf pair CTAD 同族。

## 运行

```bash
bash build_matrix.sh   # 逐格独立编译（htcc vs g++ 对照，SDK thrust 头）
```

## 真机取证（2026-12-25，HPCC SDK 环境，htcc + g++ 双对照）

| 格 | tuple 操作 | htcc | g++ |
|---|---|---|---|
| 1 | 构造 + 成员访问（基线） | OK | OK |
| 2 | member operator=（赋值族） | OK | OK |
| 3 | zip_iterator 双输出（W-SORTZIP 形态） | OK | OK |
| 4 | iterator_traits | OK | OK |
| W-GV 同构 | 值参 `thrust::tuple<int,int>` ← zip-ref（SDK 自有类型） | OK | OK |

**诚实定界结论**：

1. **最小 tuple 操作（含赋值族 operator=、zip_iterator、iterator_traits）在 htcc 下均编译
   通过——最小复现不触发代际墙**。
2. **W-GV 同构格（SDK 自有 thrust::tuple 值参 ← zip-ref）亦通过**——zip-ref → 值参 tuple
   转换在 SDK 类型内正常。

**精确根因（承 M3_REPORT + W-GV 同构格反证）**：墙是 **staged CCCL `cuda::std::tuple` 与
hcThrust `tuple_of_iterator_references`（zip-ref）的跨库类型二体性**——两个**不同** tuple
类型（CCCL tuple vs hcThrust zip-ref）之间无隐式转换桥接；上游 CCCL 3.x 类型统一故天然收。
**非 hcThrust tuple 自身缺陷**（SDK 自有 thrust::tuple 的 zip-ref→值参转换正常）——故 cugraph
修复是**模板化 operator()**（`PairT const&` 通吃两族）而非修 hcThrust。W-SORTZIP 同族：
`thrust::zip_iterator<cuda::std::tuple>` 实例化触发 hcThrust tuple 机器 tail_type/head_type
递归断裂（CCCL tuple 进入 hcThrust 迭代器机器所致）。

**元发现（与 int128/visibility 探针一致）**：本仓多项 SDK 缺口**均非最小独立复现可触发**
——缺口是**上下文/跨库依赖**的（需 staged CCCL + hcThrust 交互 / 特定消费模式），非「原语级
不支持」。最小复现探针的价值 = 定界收窄（排除朴素假设）+ 对照基线。

**状态**：缺口**保留**（cugraph 87/191 TU 为真机实证），根因已精确化为**跨库类型二体性**。
候选路径 A/B/C（消费侧手术 / 降代际 / 供应商升级 CCCL 3.x）仍有效——路径 C（hcThrust 升级
CCCL 3.x 类型统一）一次性解锁。

## 对回归门禁的影响

本探针**不能**作为 GAPS #9 的回归门禁（最小复现不触发 → 无「缺口消失」可检测）。GAPS #9
的回归验证须用**cugraph 实际失败 TU**（W-GV/W-SORTZIP 最小化）。本探针价值 = 定界收窄 +
对照基线。

## 下一步（根因深挖路径）

- 取 cugraph W-GV/W-SORTZIP 原始失败 TU 最小化复现，逐依赖剥离定位触发实例化；
- 定论后修订 GAPS #9 根因描述 + 评估供应商 hcThrust 升级 CCCL 3.x（路径 C）的解锁面。

## 版本口径

结论绑定验证时 SDK 版本；厂商平台级更新（新 SDK）后重跑再下结论。
