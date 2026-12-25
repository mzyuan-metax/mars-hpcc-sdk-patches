# 配方：FP8/FP4 硬件缺失的诚实门控（禁静默别名）

**缺口**（GAPS.md #12）：平台**无 FP8/FP4 硬件执行单元**（多项目互证：
transformer-engine / deep-gemm / sageattention / spargeattention）。FP8 家族 API 仅能
走软件量化/语义路径；FP4 无软件等价执行语义。

**门控三原则**：

1. **FP8 = 软件语义路径 + 显式声明**：
   - `Float8Tensor` 软件量化存储（dtype 保留、计算回退 fp16/bf16 上转）；
   - `torch._scaled_mm` 软件 FP8 路径实证可用（TE/deep-gemm 双口径定界）；
   - 对外结论必须分列双口径：**API 软件执行可用** + **硬件加速缺口**——
     不得把软件路径表述为「FP8 支持」。

2. **FP4 = 显式 HardwareGapError，禁静默别名**：
   ```python
   if dtype in (fp4_e2m1, fp4_e3m2) and not hardware_supports_fp4():
       raise HardwareGapError(
           "FP4 requires hardware support not present on this platform; "
           "refusing to reinterpret packed FP4 as another dtype")
   ```
   **判例教训（deep-gemm 335d38e）**：静默别名（packed FP4 按 FP8 解释）不报错、
   数值全错——比拒绝执行严重得多；已发布版本的缺陷修复只进新版本线、不回填。

3. **硬件判据可复核**：门控判据 = 计算能力取证 + intrinsic/指令面存在性核验
   （不硬编码型号结论——判据随 SDK/驱动更新复核）。

**验证方法**：门控路径双轨测试——软件执行路径数值对拍（量化误差界内）+ 硬件缺失
路径抛错断言；厂商参照 wheel 对照时注明口径差异。

**回退条件**：厂商平台级更新引入 FP8/FP4 硬件后——探针复核定界，门控转真实路径，
GAPS.md #12 状态流转（转支持）。

**来源**：transformer-engine-mars（FP8 家族诚实门控 5 项）/ deep-gemm-mars（335d38e
静默别名修复 + FP8 双口径）/ sageattention-mars / spargeattention-mars（fp8/fp4 双缺）；
台账见根 GAPS.md #12。
