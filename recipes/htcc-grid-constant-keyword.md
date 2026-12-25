# 配方：htcc 未识别 `__grid_constant__` 关键字的构建侧修复

**缺口**（GAPS.md #14 同族）：htcc 不识别 CUDA 11.7+ 的 `__grid_constant__` 内核参数
限定符（`unknown type name '__grid_constant__'`）。该限定符语义=内核参数置于 grid
constant memory（只读、全 grid 共享），用于超过传统 4KB 限制的大参数（CUDA 12.1+ 上限
32KB）。htcc **原生支持大内核参数**（32KB），仅缺该关键字语法。

**实证**（cuda-samples-mars main-mars，真机 Mars GPU）：`LargeKernelParameter` 样例
（`kernelDefault` 4KB + `kernelLargeParam` 32,764 byte 双内核）——空宏规避后编译 + 运行
"Test passed!"（两参数尺寸均通过）。

**规避（构建侧，一行 `-D`）**：

```bash
# 编译命令加空宏定义（关键字被吞掉，参数按普通值传递——htcc 原生支持大参数）
-D__grid_constant__=
# CMake：
add_compile_definitions(__grid_constant__=)
# 或 target级：
target_compile_definitions(<target> PRIVATE __grid_constant__=)
```

**验证方法**：

1. 目标内核编译通过（无 `unknown type name`）；
2. 大参数（>4KB，至 32KB）内核运行结果正确（对拍或样例自带断言）；
3. 语义注意：空宏后参数不再置于 grid constant memory，改为普通值传递——只读语义不变，
   仅存储位置不同；对绝大多数内核（参数只读）行为一致。若内核依赖 grid constant 的
   地址稳定性/性能特性，需单独评估（cuda-samples 无此依赖）。

**适用面**：任何用 `__grid_constant__` 声明大参数内核的 CUDA 源码移植到 htcc。
