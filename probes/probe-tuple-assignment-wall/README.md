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

**诚实定界结论**：**最小 tuple 操作（含赋值族 operator=、zip_iterator、iterator_traits）
在 htcc 下均编译通过——最小复现不触发代际墙**。墙的真实触发依赖 cugraph 的**具体复杂
实例化链**（W-GV/W-SORTZIP 的特定消费模式），简化 tuple 操作未重现。

**元发现（与 int128/visibility 探针一致）**：本仓多项 SDK 缺口**均非最小独立复现可触发**
——缺口是**上下文依赖**的（需实际库头文件实例化链 / 特定消费模式），非「原语级不支持」。
这收窄了根因假设，也意味着回归门禁须用实际库上下文（或原项目构建），最小复现探针的价值
= 定界收窄（排除朴素假设）+ 对照基线。

**状态**：缺口**保留**（cugraph 87/191 TU 为真机实证），但根因归属需修订——**非「hcThrust
tuple 原语不支持」**，而是**特定复杂实例化上下文**触发。候选路径 A/B/C（消费侧手术 /
降代际 / 供应商升级 CCCL 3.x）仍有效。

## 对回归门禁的影响

本探针**不能**作为 GAPS #9 的回归门禁（最小复现不触发 → 无「缺口消失」可检测）。GAPS #9
的回归验证须用**cugraph 实际失败 TU**（W-GV/W-SORTZIP 最小化）。本探针价值 = 定界收窄 +
对照基线。

## 下一步（根因深挖路径）

- 取 cugraph W-GV/W-SORTZIP 原始失败 TU 最小化复现，逐依赖剥离定位触发实例化；
- 定论后修订 GAPS #9 根因描述 + 评估供应商 hcThrust 升级 CCCL 3.x（路径 C）的解锁面。

## 版本口径

结论绑定验证时 SDK 版本；厂商平台级更新（新 SDK）后重跑再下结论。
