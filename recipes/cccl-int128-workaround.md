# 配方：htcc `__int128` 表达式缺口的三层规避

**缺口**（GAPS.md #7）：htcc 设备端 `__int128` **类型上下文 OK / 表达式拒**——
任何含 int128 的运算/转换表达式（含迭代器 difference_type 推导链）编译失败。
跨项目 2/2（cuml W-C1 iota-diff 墙 + cudf P11b/P12 同族）。

**三层规避（按优先级）**：

1. **staged 头文件补丁**（首选，一处修复全链生效）：
   `patches/3.10.2.6/cccl-iota-diff/patch_cccl_iota_diff.py`——CCCL
   `__get_wider_signed` 的 int128 分支回落 `long long`（与非 int128 平台分支同构；
   8 字节起点差值不会超出 long long 范围）。单行替换、`MARS-PATCH-IOTA-DIFF`
   marker 幂等、`_CCCL_HAS_INT128` 全局语义不动。
   应用：`python3 patch_cccl_iota_diff.py <staged CCCL 树>/cuda/__fwd/iterator.h`。

2. **`__HPCCCC__` 门控预处理器包裹**（消费侧代码自有 int128 时）：
   int128 累加器/分支用 `#if !defined(__HPCCCC__)` 或 `__HPCCCC__` 分支门控，
   Mars 路径走 64 位等价实现（cudf P12 mul_overflow 同型先例）。

3. **类型精确 trap**（不可达路径显性化）：
   ```cpp
   if constexpr (std::is_same_v<std::remove_cv_t<T>, __int128> ||
                 std::is_same_v<std::remove_cv_t<T>, __uint128_t>)
     __builtin_trap();   // 显性失败，勿静默错值
   ```
   **纪律（gpu-specs trap 宽度判例）**：trap 条件必须类型精确——
   `sizeof(T) > 8` 尺寸代理会误伤 >8B 复合累加器（如 24B fused_sums）导致
   合法路径 device-trap CRASH；复合类型含 int128 的不可达路径由上游 dispatch
   阻断（第二道防线）+ 编译错兜底（显性）。

**验证方法**：最小表达式矩阵探针（类型上下文 vs 运算 vs static_cast vs 迭代器
difference_type 逐格）；修复侧用 iota-diff 补丁后消费链（counting_iterator →
for_each）编译 + 数值对拍。

**回退条件**：无——本配方只改差值类型推导（语义充分）与显性化失败路径，
不改变任何可达路径的数值语义。

**来源**：cuml-mars（W-C1）/ cudf-mars（P11b/P12）；台账链接见根 GAPS.md。
