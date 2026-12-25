# 配方：PTX 指令 → ROCm C++ 实现移植替代（策略）

> **状态：策略登记（指令层定界稍后启动）**——本配方记录用户确立的处理方向，供后续
> 指令层定界与 PTX 依赖 kernel 移植时执行。

## 背景

htcc/cu-bridge **无 PTX 指令级翻译**（GAPS #6 指令轴：htcc 内联汇编约束面仅 `r`，
PTX 助记符如 `mov.s32`/`mov.u64` 对 htcore 目标 `invalid instruction`）。依赖内联 PTX
的 CUDA kernel（warp shuffle/ballot、MMA、内存操作、`asm` 块）**无法直接编译**。
faiss/gpu、flash-attention、block-sparse 等库的 PTX 密集面是主要受阻来源。

## 策略（用户确立，2026-12-25）

**遇 PTX 指令 → 借鉴 ROCm 的 C++ 实现 → 移植入本补丁包 → 后续遇该 PTX 指令执行相应
移植代码。**

工作流：

1. **识别 PTX 依赖**：定界 kernel 中每处内联 PTX 的语义（做什么操作：shuffle / vote /
   MMA / ld-st / 原子 / 特殊寄存器）；
2. **借鉴 ROCm C++ 实现**：ROCm 栈（hipCUB / rocPRC / MIOpen / hip 头文件）对同类操作
   提供 **C++ 级**实现（AMD 侧以 C++ 内禀/其汇编抽象表达同语义）——以其为移植参照源，
   取 C++ 算法/内禀结构，**不搬 AMD 汇编**；
3. **移植入补丁包**：C++ 替代实现落入本仓（`patches/` 或 `recipes/` 附源码），适配
   Mars/htcore（64-lane warp、htcc 内禀、`__HPCCCC__` 门控），幂等/可审计；
4. **执行相应代码**：后续移植遇同一 PTX 语义 → 引用补丁包对应 C++ 替代（include /
   编译期替换），绕开 PTX 翻译。

## 适配要点（Mars 侧）

- **warp 语义**：Mars 64-lane warp——32-lane PTX shuffle/ballot 语义按 gpu-specs 已裁决
  模式处理（独立 32 组 / 64 位掩码，见 `mars-hpcc-gpu-specs` §4 实证表）；
- **内禀替代优先**：htcc 支持的内建（`__shfl_sync` 族 / `__ballot_sync` / atomics）优先于
  手写——PTX 语义能映射到内禀的直接映射；
- **门控**：替代实现以 `__HPCCCC__` / 编译期分支门控，NVIDIA 路径保留原 PTX（如可双栈）；
- **诚实定界**：无法 C++ 化的 PTX（如特定 cooperative kernel / 硬件专用指令）→ 诚实缺口，
  不硬凑。

## 与既有缺口的关系

- **GAPS #6**（asm 约束面）：本配方是其**指令轴**的处置方向（约束轴已定界：仅 `r`）；
- **faiss/gpu PTX 密集面**（faiss-mars COVERAGE §3.1）：76 处 asm/PTX 引用——本配方为其
  长期处置路线（当前 faiss GPU 面走厂商包，本配方备用）；
- **flash-attention / block-sparse / flash-moba**：MMA/warp PTX 面——htcore 原生重写已走
  hctlass cute 路线（不经 PTX），本配方为其 PTX 残留面的补充处置。

## 执行前提

- **指令层定界启动后**：htcore 目标有效内联汇编指令集 + 约束组合定界（GAPS #6 指令轴
  独立工作项）——本配方的「C++ 替代」与「htcc 原生内禀能力」边界以该定界为准；
- 每处移植须真机验证（实证闸）+ 数值对拍（替代语义等价）。
