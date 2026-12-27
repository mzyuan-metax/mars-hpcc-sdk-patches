# 不执行清单（DO-NOT-EXECUTE Ledger）

> **定位**：仓内硬性死路台账——条目列入即「无需再调研 / 不再尝试」。本清单对
> **判死封口**：死路结论经定界证据支撑、经 Boss 通知入册后，后续项目/会话不再对其
> 重复调研或尝试。
>
> **与 GAPS.md 分工**：`GAPS.md` 管「缺口与处置」——四态流转（支持 / 不支持 /
> 初判不支持 / 转支持）+ 三分类（① 头文件级可修 / ② 自研源码线可修 / ③ 死路诚实门控）；
> 本清单管「判死封口」——只收③类中经 Boss 定死入册的硬性死路。双段口径条目
> （如 GAPS #24：某段②条件可行 + 某段③死路）只把**死路段**入册本清单，
> 条件段仍留 GAPS 跟踪（探针在途 / 终判在途的线不入册，见「明确不入册」节）。
>
> **交叉链接**：
> - **平台级台账**：`mars-hpcc-agents` 仓 `KNOWN-DEAD-ENDS.md`——跨项目死路结论的
>   权威源；本清单 = 仓内执行面。状态：**PR#7 评审中**（分支
>   `docs/known-dead-ends-ledger`，截至 2026-12-27 未入 main）；两边编号与口径对齐
>   （平台 DE-001/DE-002 ↔ 本清单 DE-001/DE-002），入册/移出随平台台账同步。
> - **仓内**：`GAPS.md` #24（nvJitLink 段 ③ 死路 + libNVVM 同族段）、
>   `patches/mars-compat-headers/nvJitLink.h`（头桩，声明/链接解析支撑）。
> - **来源 item**：Boss item 16（nvJitLink/libNVVM 调研，阶段 0+1 + 探针 C1）、
>   Boss item 27（入册指示）、Boss item 29（候补勾选结果 → DE-003）。

## 条目字段（入册必填）

| 字段 | 说明 |
|---|---|
| 编号 | `DE-<NNN>`，与平台台账编号对齐 |
| 对象 | 死路对应的 API 族 / 输入路径 / 内核范式 |
| 死路结论 | 一句话判死口径 |
| 证据等级 | 对齐四级证据分级（[本地实测] / [技能校准] / [静态推断] / [台账实测]），逐条标注「静态可证」或「实证」；性质注明：指令级 / 物理约束 / 发行面（API 面）/ 运行时语义约束 |
| 定界日期 | 死路结论定界（探针/调研）完成日 |
| 来源 item | Boss item / 调研 item 编号 |
| 交叉链接 | GAPS 条目、平台台账条目、门控配方/补丁族 |
| 复评条件 | 平台级更新（新 SDK/驱动/厂商包）时可重定界——与 sdk-patches 重定界纪律一致：旧结论不自动外推，复跑探针套件复核；缺口消失按探针协议「初判不支持→转支持」移出本清单并留证据链接 |

## 台账

### DE-001 nvJitLink LTOIR 输入路径（jitLto 主线）

- **对象**：nvJitLink LTOIR 输入路径（`AddData` 收 LTOIR blob /
  `GetLinkedLTOIR` / `GetLinkedLTOIRSize` 等 LTOIR 族 API；cuda-samples jitLto
  样例主线）。
- **死路结论**：`hcJitInputType` 无 LTOIR 类型且无 LTOIR 生成面——LTOIR 路径在本
  平台无实现面，jitLto 主线不再尝试。
- **证据等级**：**静态可证**——本地 SDK 3.10.2.6 `hcJitInputType` 枚举 5 型实测
  （Bitcode / DeviceObject / Fatbinary / Object / Library，无 LTOIR 成员）+
  无 LTOIR 生成面 [本地实测 + 静态推断]；性质 = 发行面（API 面）缺口。
- **门控配方**：`AddData(LTOIR)` → `NVJITLINK_ERROR_LTO_NOT_ENABLED`（或
  `INVALID_INPUT`）；`GetLinkedLTOIR` / `GetLinkedLTOIRSize` → `NOT_FOUND`；
  族 README 记边界 + 互链 GAPS #24。
- **定界日期**：2026-12-27
- **来源 item**：Boss item 16 阶段 0+1 调研（hcJitInputType 枚举实测）+
  Boss item 27 入册指示。
- **交叉链接**：`GAPS.md` #24（③ 死路段）；平台 `KNOWN-DEAD-ENDS.md` DE-001
  （PR#7 评审中）；头桩 `patches/mars-compat-headers/nvJitLink.h`。
- **复评条件**：平台级更新（新 SDK/驱动）后重定界——复跑枚举与 LTOIR 生成面核查；
  出现 LTOIR 输入类型或生成面即触发重评。

### DE-002 libNVVM 全族

- **对象**：libNVVM 全族（`nvvmCompileProgram` / `nvvmLinkProgram` 等 10 函数；
  cuda-samples 7_libNVVM 样例族）。
- **死路结论**：htcc 无公开 IR 输入面——libNVVM 族在本平台无编译路径，全族不再
  尝试。
- **证据等级**：**实证**——探针 C1 判负（2026-12-27）[台账实测（探针实证）]；
  性质 = 指令级（编译器 IR 输入面）。定界证据：`.ll`/`.bc` 默认输入走 host 路径
  （设备 triple 被重写）；SDK 设备 triple kernellib.bc 崩后端；`-fatbc`/
  `-device-bc` 对 IR 静默无产物（对照组 `-x hpcc` × `-fatbc` 正常出产物）；
  `-hpcc-device-input` 对 IR 出 ARCv3 回退桩；device-lib 注入槽消费 `.bc` 但
  NVVM 约定 IR 函数 0 存活——平台设备 kernel 约定 = `marsgpu_kernel` calling
  convention + `addrspace(1)` + `llvm.htc.*` 内建。
- **门控配方**：nvvm shim 全族返回 `NVVM_ERROR_LIBRARY`（或头桩 inline 同族处理）
  + 诚实文档（消费面评估：7_libNVVM 样例台账已记不支持；torch/triton/cupy 零
  libNVVM 消费）。
- **定界日期**：2026-12-27
- **来源 item**：Boss item 16 探针 C1 + Boss item 27 入册指示。
- **交叉链接**：`GAPS.md` #24（libNVVM 同族段）；平台 `KNOWN-DEAD-ENDS.md`
  DE-002（PR#7 评审中）。
- **复评条件**：平台级更新后重定界——复跑探针 C1（IR 输入面矩阵）；htcc 出现公开
  IR 输入面即触发重评。

### DE-003 FP8/FP4/MXFP8 硬件加速

- **对象**：FP8/FP4/MXFP8 硬件加速（Mars GPU 现世代 htcore 目标：htcore1000；
  FP8 硬件加速需 htcore1600 系）。
- **死路结论**：htcore1000 无 FP8/FP4/MXFP8 硬件加速单元——**硬件加速路径死路**。
  **口径边界**：死路仅指硬件加速；FP8 相关 **API 软件执行路径不是死路**——
  transformer-engine-mars 等已走软件量化路径（Float8Tensor 软件量化存储、
  `torch._scaled_mm` 软件 FP8 路径实证）；deep-gemm FP8 门控双口径（API 软件执行
  可用 + 硬件加速缺口分列）同此口径。防「不支持」判定过宽。
- **证据等级**：**静态可证**——硬件规格口径：现世代 Mars GPU（htcore1000）无
  FP8/FP4 硬件加速，FP8 硬件加速需 htcore1600 系 [技能校准 + 静态推断]；性质 =
  物理约束（硬件执行单元）。引用来源：mars-hpcc-gpu-specs 规格、
  transformer-engine / deep-gemm 门控先例。
- **门控配方**：fp8/fp4/mxfp8 硬件路径探测（设备能力查询）→ 未命中则诚实门控
  回退软件路径（软件量化/dequant 路线）；**API 软件执行能力不门控**（只门控
  硬件加速）。
- **定界日期**：2026-12-27
- **来源 item**：Boss item 27 候补清单勾选结果（item 29）+ Boss item 16 调研背景。
- **交叉链接**：`GAPS.md` #12（FP8/FP4 硬件执行单元缺失——门控口径）；先例 =
  transformer-engine-mars FP8 软件量化路径（Float8Tensor + `torch._scaled_mm`
  软件 FP8 实证）、deep-gemm-mars FP8 硬件门控双口径；平台 `KNOWN-DEAD-ENDS.md`
  ——截至 2026-12-27（PR#7 评审中）无对应条目，平台台账后续如入册本死路，同步
  互链。
- **复评条件**：平台级更新（htcore1600 系带 FP8 硬件）后重定界——复跑硬件路径
  探测；硬件加速单元出现即触发重评。

### DE-004 NV PTX 文本 / CUBIN 输入消费（nvJitLink shim 相邻路径）

- **对象**：nvJitLink shim「NVIDIA PTX 文本作为平台 JIT 链接输入消费」路径
  （`hcLinkAddData(hcJitInputBitcode, PTX 文本)`）；及相邻「NVIDIA CUBIN 输入执行
  消费」路径（ISA 级）。
- **死路结论**：Mars 平台链接器无 PTX 前端，PTX 文本不可作为 `hcJitInputBitcode`
  消费；NVIDIA CUBIN 与 htcore 目标 ISA 不同，链接产物不可在 Mars GPU 执行。
  **可行面 = 源码/bitcode 路径＋诚实拒绝**（可行面本身不入册——GAPS #24 ②段
  shim 线另案终判落库）。
- **证据等级**：**实证（D 级，探针 B 2026-12-27 真机）**——`AddData(Bitcode 标签,
  NV PTX 文本)` → 内容嗅探拒绝（`GetDataType input data type is unknown`）、显式
  INTERNAL 失败、无静默假成功；DeviceObject/Object 类型拒绝（hcError 200）
  [实证]；**静态（E 级）**：libhcruntime.so 无 PTX 解析器痕迹（strings 仅
  ptxVersion 结构字段）；ROCm 自身链接器同型断层（`hipJitInputPtx` 标注 "Cuda
  only"、实际支持面仅 LLVM bitcode 族）；仓内既有结论「htcc/cu-bridge 无 PTX
  指令级翻译」（`recipes/ptx-rocm-cxx-substitution.md`，用户确立 2026-12-25）。
  性质 = 指令级（PTX 前端/输入面）＋物理约束（ISA 断层）。
- **门控配方**：诚实拒绝（显式失败码，无静默假成功——真 PTX 文本 → INTERNAL
  实测口径）＋引导消费方走源码/bitcode 路径（平台 rtc/AOT 预转容器形态：专有头
  magic＋偏移 16 LLVM bitcode magic）。
- **定界日期**：2026-12-27
- **来源 item**：Boss item 27-B（ROCm 参照调研）＋ item 28 裁决（老板确认 DE-004
  入册，2026-12-27）。
- **交叉链接**：`GAPS.md` #24（②段 shim 线确证可行，不入册）；27-B 报告 §4 提案稿
  存档（`/home/yuanmingzhuo/orca/workspaces/mars-hpcc-sdk-patches/rocm-ptx-ref/REPORT-27B-rocm-jit-link-reference.md`，
  参考）；`recipes/ptx-rocm-cxx-substitution.md`（指令轴替代策略）；`GAPS.md` #6
  （asm 约束面，指令轴独立工作项）；mars-hpcc-dev-runtime 技能（hcrtc/hcLink API 面）。
- **复评条件**：① 厂商平台级更新引入 PTX 前端（新 SDK→探针套件重跑，旧结论不自动
  外推）；② 出现可信 PTX→LLVM IR 第三方前端并过实证闸（死路收窄为「无前端」而非
  「不可实现」）。

## 候补清单（Boss 勾选流转中；未勾选者保持候补、不作主张）

有界扫描技能库（`~/.dsh/skills/*/SKILL.md` 及 references、`mars-hpcc-agents/skills/`）
内已定界的指令级墙，仅列候选、不展开成新调研。部分候补与 GAPS 既有条目重叠
（如 `l` 约束 = GAPS #6、FP8/FP4 = GAPS #12）——重叠项是否同时入册封口，由 Boss
勾选时定。**勾选流转**：被勾选条目就地标注「已勾选入册」并升格入台账（如 C2 →
DE-003，2026-12-27 Boss item 29）；未勾选条目原样保留候补状态（留后续改主意）。

| # | 候补 | 一行理由 | 证据等级 | 来源技能/文件 |
|---|---|---|---|---|
| C1 | AWQ/GPTQ Marlin 族 NVIDIA 内联 PTX MMA 墙（`mma.sync`/`lop3.b32`） | 手写 PTX MMA 内核与 64-lane/16x16x16 执行模型架构性不兼容；已定界到指令族级并落替代路由（portable dequant / C++ 重写） | 实证（项目级定界 + 替代路径实证） | mars-hpcc-ctranslate2 SKILL.md（AWQ portable dequant 路由）；mars-hpcc-sageattention SKILL.md（SM80 PTX MMA 不兼容）；mars-hpcc-hcoplib SKILL.md（GPTQ Marlin 开关） |
| C2 | ~~FP8/FP4/MXFP8 无硬件加速~~ **已勾选入册 DE-003（Boss item 29，2026-12-27）** | 平台硬件事实（多项目互证）：FP8 家族仅软件量化/语义路径，FP4 入口须显式 HardwareGapError 门控 | 实证（CC 取证定界 + 跨项目互证；GAPS #12 在案） | mars-hpcc-gpu-specs SKILL.md「待验证」节；mars-hpcc-transformer-engine / deep-gemm / sageattention / spargeattention SKILL.md |
| C3 | htcc 内联汇编 `l`（64 位）寄存器约束墙 | `invalid input constraint 'l'`；探针实证约束面仅 `r` 识别，`l`/`h`/`f`/`d` 全拒 | 实证（probe-asm-constraint-matrix；GAPS #6 在案） | mars-hpcc-apex SKILL.md（group_norm/fast_layer_norm 缺口）；GAPS #6；recipes/ptx-rocm-cxx-substitution.md |
| C4 | DeepEP 设备侧 IPC 队列自旋信令死锁 | 设备侧自旋信令在本硬件实证死锁（运行时语义约束）；已交付 HCCL 编排式等价实现封口 | 实证（双卡真机实证） | mars-hpcc-deep-ep SKILL.md |
| C5 | spconv pccm/cumm 代码生成架构不兼容 | 代码生成架构与目标栈编译链不兼容，直接构建路线已否决；已以纯 PyTorch 原语重写封口 | 实证（构建否决实证） | mars-hpcc-spconv SKILL.md |
| C6 | flash-kda 上游 SM90 CUTLASS/cute 内核轨 | SM90-only CUTLASS/cute 源码经 cu-bridge 死路（实证）；已以 fla fused_recurrent_kda 路线封口 | 实证（探针实证） | mars-hpcc-flash-kda SKILL.md |

## 明确不入册

- **nvJitLink PTX/cubin shim 线（GAPS #24 nvJitLink 段 ② 条件可行档）**——探针 B
  在途 + Boss ROCm 参照指示在评（Boss item 27 B），结论落定再议口径；对应平台台账
  `KNOWN-DEAD-ENDS.md`「待复评占位 DE-P1」（非死路，不入死路计数）。本线**不**按
  死路封口，待真机终判后按结果入册或转支持。

## 维护规则

1. **入册通道**：此后 item 关闭的死路结论由 **Boss 通知入册**（执行面经 mars-dev
   转报）；不得自行把「初判不支持」或调研中结论写入台账。
2. **证据闸**：入册需证据等级支撑——**死路也须定界，防「不支持」判定过宽**
   （AWQ 案例教训：上游内核墙不等于整个功能死路，portable dequant 路由已实证；
   死路结论须定界到具体指令族/路径级，不得笼统封整个功能面）。
3. **复评**：平台级更新（新 SDK/驱动/厂商包）后可重定界——复跑探针套件，旧结论
   不自动外推；缺口消失按探针协议「初判不支持→转支持」移出本清单并留证据链接
   （与 sdk-patches 重定界纪律、GAPS.md 维护规则一致）。
4. **与平台台账同步**：`mars-hpcc-agents` `KNOWN-DEAD-ENDS.md` 为跨项目权威源；
   本清单条目编号、口径、入册/移出与平台台账保持一致，双写不冲突。
5. **候补不入册**：候补清单仅供 Boss 勾选；未经勾选不登记、不作主张、不计入死路
   封口。
