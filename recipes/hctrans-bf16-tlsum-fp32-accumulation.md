# 配方：hcTriton bf16 tile 级 `tl.sum` 缺口 → fp32 累加规避

**缺口**（GAPS.md #2）：hcTriton mars 后端对 **bf16 tile 的 `tl.sum`** 存在 lowering
缺口——MLIR→LLIR `unrealized_conversion_cast i16→bf16` 失败，bf16 tile 直接 `tl.sum`
编译失败（fp16 同构代码正常）。来源：flash-prefill-mars 真机实证。

**规避（一行改写，语义等价）**：

```python
# 缺口形态（编译失败）：
acc = tl.sum(q_bf16, axis=0)          # q_bf16: bf16 tile

# 规避：先升 fp32 再归约（fp32 累加，精度反而更稳）
acc = tl.sum(q_bf16.to(tl.float32), axis=0)
```

**适用条件**：凡 Mars GPU Triton kernel 中对 bf16 tile 做 `tl.sum`/reduction——
计数类归约同样走 fp32（flash-prefill 计数同修）。fp16 tile 不受影响，无需改写。

**验证方法**：同构 kernel bf16 vs fp16 vs fp32 参考三方对拍（fp32 累加路径与 fp16
路径数值应一致到 bf16 舍入带内）；后端修复后复验转支持（探针 `probe-bf16-tlsum/` 待建）。

**回退条件**：无——fp32 累加只升精度不降语义；若后端修复，删除 `.to(tl.float32)`
即回到原形态。

**来源**：flash-prefill-mars（AGENTS.md 已知限制 + ops-coverage 实证）；台账见根 GAPS.md #2。
