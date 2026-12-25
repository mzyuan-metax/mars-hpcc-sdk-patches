# probe-asm-constraint-matrix —— htcc 内联汇编约束面定界矩阵

**对应缺口**：GAPS.md #6——htcc 内联汇编约束面仅 32 位整型、不支持 64 位 `l` 寄存器约束。
来源：apex group_norm/fast_layer_norm + flash-moba LDSM lane 约束 + autodock mov.b64（跨项目 3）。

## 运行

```bash
bash build_matrix.sh   # 逐格独立编译（htcc），记录各约束 OK/REJECT
```

## 真机取证（2026-12-25，HPCC SDK 环境，htcc）

| 格 | 约束 | 操作数 | htcc 结果 | 错误类 |
|---|---|---|---|---|
| r32 | `r` | 32 位整型 | 约束解析过，倒在指令 | `invalid instruction`（指令层） |
| l64 | `l` | 64 位整型 | **REJECT** | `invalid output constraint`（约束层） |
| h32 | `h` | 16 位 | **REJECT** | `invalid output constraint` |
| f32 | `f` | 浮点 | **REJECT** | `invalid output constraint` |
| d64 | `d` | 64 位浮点 | **REJECT** | `invalid output constraint` |
| ld64_ptr | `l` | 指针 | **REJECT** | `invalid output constraint` |

**诚实定界结论**：

1. **约束面定界（干净轴）**：htcc 内联汇编**仅识别 `r` 约束**（32 位寄存器）；`l`（64 位）/
   `h` / `f` / `d` 全部 `invalid output constraint`（前端约束解析层拒绝）——**GAPS #6 成立
   且扩展**（不止缺 `l`，`h`/`f`/`d` 亦缺）。
2. **指令层噪声（独立轴，不影响约束结论）**：r32 格约束解析通过但 `mov.s32` 报
   `invalid instruction`——本探针用 PTX 助记符，而 htcc 目标为 htcore（非 NVIDIA PTX），
   指令集不匹配。**约束有效性**（本缺口关注轴）与**指令有效性**（目标 ISA）是两个独立维度；
   `invalid output constraint` 是前端解析期错误，先于指令校验，故约束定界不受指令噪声污染。

**状态**：缺口**确认 + 扩展**（GAPS #6：约束面仅 `r`）。规避 = memcpy / C++ 重解释 /
内建函数替代（跨项目 3 先例：apex / flash-moba / autodock）。

## 对回归门禁的影响

本探针可作 GAPS #6 的回归门禁：`l`/`h`/`f`/`d` 格若未来变为约束解析通过（不再
`invalid output constraint`）→ **缺口消失告警「转支持」**（htcc 扩展约束面）。指令层
若需端到端验证，须换 htcore 目标指令（另行定界，非本缺口轴）。

## 下一步

- 指令层定界（独立工作项）：htcore 目标的有效内联汇编指令集 + 约束组合（若 htcc 支持
  设备端 asm 端到端）；
- 约束面扩展后复跑本格矩阵，`l`/`h`/`f`/`d` 转 OK 即更新 GAPS #6 转支持。

## 版本口径

结论绑定验证时 SDK 版本；厂商平台级更新（新 SDK）后重跑再下结论。
