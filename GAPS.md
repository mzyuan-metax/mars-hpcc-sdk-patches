# 平台缺口台账（跨版本）

> 四态口径（`mars-hpcc-github` §5A）：支持 ✅ / 不支持 ❌（原因具体）/ 初判不支持 ⏳ / 转支持 ⬆️。
> 与平台技能「待验证 / 已知缺口」节互链（dev-cpp / dev-libraries / dev-frameworks /
> dev-overview / gpu-specs / offline-build）；真卡验证后双写结论。
> 可修复性分类见 README「定位」：① 头文件级可修 ② 自研源码线可修 ③ 死路诚实门控。

| # | 缺口 | 层 | 类 | 规避 / 等价实现 | 来源项目 | 技能台账 | 状态 |
|---|---|---|---|---|---|---|---|
| 1 | hcTriton `hpcc.shfl.sync` op 未注册（MLIR→LLIR 翻译层） | codegen | ② | 路线选择规避（recurrent / 包内等价 kernel）；触发边界矩阵测绘中 | flash-kda / flash-linear-attention（跨项目 2/2） | dev-cpp | ⏳ |
| 2 | hcTriton bf16 tile 级 `tl.sum` lowering 缺口（`unrealized_conversion_cast i16→bf16`） | codegen | ② | `tl.sum(x.to(tl.float32))` fp32 累加 | flash-prefill | dev-frameworks | ✅ 探针复现（bf16 败于 MLIR→LLIR / fp16 正常 / fp32 累加规避有效；最小复现即触发——与库上下文依赖项不同） |
| 3 | hcTriton `tl.trans` 独立 store 结果错乱（操作数路径正常） | codegen | ② | `tl.dot(a, tl.trans(b))` 操作数路径；xfail + 诊断脚本跟踪 | flagtree | dev-frameworks | ⏳ |
| 4 | `torch.einsum` 3D 无批操作数 hpcc 后端结果错误 | htPyTorch lowering | ② | 测试参考改 matmul/bmm | block-sparse-attn | dev-frameworks | ⏳（1/2） |
| 5 | hcTriton pow/gelu 融合 CompilationError | codegen | ② | kernel 改写（纯 matmul 路径可用） | xformers | offline-build | ⏳ |
| 6 | htcc 内联汇编约束面仅 `r`（32 位整型）；`l`/`h`/`f`/`d` 均 `invalid output constraint` | 编译器本体 | ③ | memcpy / C++ 重解释 / 内建替代（跨项目计数 4）；**指令轴处置 = PTX→ROCm C++ 移植替代**（`recipes/ptx-rocm-cxx-substitution.md`）——**faiss-mars 规模化验证（2026-12-25）**：faiss/gpu 62 处 `l`-约束 PTX（global 访存 ld/st.global + v2/v4 向量）经启用上游自带 `USE_AMD_ROCM` C++ 路径（`__builtin_nontemporal_load`/`ext_vector_type`，htcc clang 基支持）+ PtxUtils warp 原语 C++ 适配（getBitfield/getLaneId 移位替代 `bfe`/`%laneid`）全数消解 → `libfaiss_gpu.a` 源码构建通过（68MB / 2108 GPU 符号 / Flat·IVFFlat·IVFPQ·IVFSQ·BinaryFlat 全索引族 + StandardGpuResources）；真卡对拍闭环（2026-12-26：GpuIndexFlatL2 + IVFFlat 对拍 CPU 通过，见 #23） | flash-moba / apex / autodock-gpu / cuda-samples / **faiss-mars** | dev-cpp | ✅ 确认+扩展+**recipe 规模化验证**（faiss/gpu 全 GPU 库源码构建通过；探针实证仅 `r` 识别；指令层 PTX/htcore 不匹配为独立噪声轴） |
| 7 | htcc 设备端不支持 `__int128` 运算表达式 | 编译器本体 | ③ | staged CCCL 补丁（`patches/cccl-iota-diff/`）+ `__HPCCCC__` 门控 + 类型精确 trap | cuml / cudf（2/2） | dev-cpp | ⚠️ 根因精确化：孤立 int128（host+设备）**不触发**——触发在 CCCL `__get_wider_signed`→`counting_iterator::difference_type`=int128→hc_cub for_each `static_cast<size_type>` 链；iota-diff 补丁源头回落有效 |
| 8 | htcc 不传播 `VISIBILITY_PRESET hidden` + namespace 导出宏 | 编译器本体 | ③ | CMake preset 改 default（`recipes/htcc-visibility-preset-fix.md`） | cudf / cuml（2/2） | dev-cpp | ⚠️ 定界收窄：host-only **与最小 CUDA 路径**复现均**不触发**（htcc 两路径均正确传播）——触发器收窄至 cudf 特定 CMake 配置（双 preset + CUDF_EXPORT 复合宏）；待 P86 原始 CMake target 最小化 |
| 9 | hcThrust↔`cuda::std::tuple` 代际二体性墙（87/191 TU） | 库代际 | ①/② | 消费侧手术（路径 A/B：operator() 模板化 / zip 实例化剔除）；供应商升级 CCCL 3.x（路径 C 一次性解锁） | cugraph / cudf / cuda-samples | dev-libraries | ✅ 根因精确化：**staged CCCL `cuda::std::tuple` 与 hcThrust zip-ref 跨库类型二体性**（无隐式转换桥接；SDK 自有 thrust::tuple zip-ref→值参转换正常故非 hcThrust 自身缺陷）；W-GV/W-SORTZIP 实证；cuda-samples segmentationTreeThrust（`thrust::minimum<cuda::std::tuple>` 不匹配）同族 |
| 10 | hcCUB `TransformReduce` 代际缺口（含 TopK/Find/MergePairs 同族） | 库代际 | ① | 等价手术包 `patches/cccl-transform-reduce/`（Reduce + transform-iterator） | cugraph / cudf | dev-libraries | ✅ 手术包入仓 |
| 11 | cuFile/GDS 全栈缺失（内核模块不可移植） | 硬件/内核 | ③ | kvikio CompatMode POSIX / 本地 IO 路径；死路定界七项核查 | rapidsmpf 勘察 | dev-overview | ✅ 死路定界 |
| 12 | FP8/FP4 硬件执行单元缺失 | 硬件 | ③ | 软件量化语义路径 + 显式 HardwareGapError 门控（禁静默别名） | TE / deep-gemm / sage / sparge | gpu-specs | ✅ 门控口径 |
| 13 | hcFaiss 不在真机 SDK 主发行面 | 发行 | ③ | **三形态**：① 厂商 GPU 包 `hpcc-hcfaiss-1.10.0`（真机验证 GPU 4/6 PASS——Flat/IVFFlat/IVFPQ/IVFSQ 与 CPU 逐位一致，HNSW/独立 SQ 无 GPU clone）② faiss-mars CPU 路线 1.16.1（官方 oracle 100%）③ **faiss 1.10.0 GPU 源码自建打通（2026-12-25）**：`libfaiss_gpu.a` 源码构建 + 全索引族符号（GAPS #6 PTX→ROCm C++ recipe 规模化验证；源码自主可控、可审计可重建）；**真卡对拍闭环（2026-12-26：FlatL2 + IVFFlat PASS，wheel 已发布 v1.16.1-gpu / v1.10.0）**；选型口径见 faiss-mars COVERAGE §3.1.1 | faiss-mars / 厂商包 | dev-libraries | ✅ 厂商包验证在案 + **源码自建路线打通 + 真卡对拍闭环** |
| 14 | libcu++ `<cuda/cmath>` 伞头 + `cuda::ceil_div` 缺失（htcc 兼容树只有 `<cuda/std/cmath>`） | 库头 | ① | **兼容头 `patches/mars-compat-headers/cuda/cmath`**（转发 SDK `<cuda/std/cmath>` + 自带 `cuda::ceil_div` 纯算术模板，消费源码零改动） | cuda-samples（vectorAdd / simpleAtomicIntrinsics） | dev-libraries | ⬆️ **转支持（真机实证 2026-12-25）**：vectorAdd 运行「CPU and GPU answers match」、simpleAtomicIntrinsics 原子结果精确；**harness 闭环复证 build+run 双 pass（exit 0）** |
| 15 | htcc 未识别 `__grid_constant__` 内核参数限定符（CUDA 11.7+；htcc 原生支持 32KB 大参数，仅缺语法） | 编译器本体 | ③→构建侧 | **recipe `recipes/htcc-grid-constant-keyword.md`**（`-D__grid_constant__=` 空宏，关键字吞掉、参数普通值传递） | cuda-samples（LargeKernelParameter） | dev-cpp | ⬆️ **转支持（真机实证 2026-12-25）**：4KB + 32,764 byte 双内核「Test passed!」；**harness 闭环复证 build+run 双 pass（exit 0）** |
| 16 | htcc cooperative_groups 缺 `block_tile_memory`（CUDA 12.5+ 新 tile API） | 编译器本体 | ② 候选 | 需 CG tile 抽象等价模拟（shared 载体 + meta-group 查询 + tile 归约）——非平凡模板工程，待专门探针定界 | cuda-samples（reduction） | dev-cpp | ⏳ 初判不支持（真机复现 `no member named 'block_tile_memory'`；模拟可行性待探针） |
| 17 | cu-bridge 缺图形互操作注册符号 `wcudaGraphicsGLRegisterBuffer/Image`（runtime_cu/symbol_cu/stubs 全库无实现） | 库/驱动 | ③ | 诚实定界——平台无 GL 互操作注册面；15 样例（含 nbody/boxFilter 等源码引用 GL 互操作而被牵连者）统一归此；cu-bridge 若补该符号可批量转支持 | cuda-samples（FunctionPointers/Mandelbrot/boxFilter/nbody 等 15） | dev-libraries | ✅ 死路定界（真机 undefined symbol 全数定因） |
| 18 | SDK driver API 缺 locality domain（`hcDrvDevApResource*_st.localityDomainId` / `CU_DEVICE_ATTRIBUTE_LOCALITY_DOMAIN_*`） | 驱动 | ③ | 诚实定界——driver 结构/枚举缺口 | cuda-samples（localityDomains / localityDomainsDrv） | dev-runtime | ✅ 死路定界（真机 `no member`/`not declared`） |
| 19 | cu-bridge `wcudaGraphAddNode` 签名与上游 `cudaGraphAddNode` 代际不匹配 | 库/驱动 | ③/① 候选 | 定界——若头级可桥接则 ①（compat 头），否则 ③ | cuda-samples（simpleCudaGraphs） | dev-runtime | ⏳ 初判不支持（真机 `no matching function for call to 'wcudaGraphAddNode'`） |
| 20 | PTX JIT / NVRTC 驱动模块加载失败（`GetDataType input data type is unknown` / `ModuleLoad get input data type error`） | 工具链/驱动 | ③ | 诚实定界——无 PTX JIT/NVRTC 驱动加载面；`recipes/ptx-rocm-cxx-substitution.md` 为指令轴替代方向 | cuda-samples（matrixMulDynlinkJIT / ptxjit / memMapIPCDrv） | dev-overview | ✅ 死路定界（真机 PTX JIT log 报错） |
| 21 | CUDA tile 编程模型（C++20 tile）htcc 不支持——上游 CMake 主动 `SAMPLE_SKIP_BUILD` | 编译器本体 | ②/③ 候选 | 上游显式豁免（需 C++20/tile 能力）；htcc 是否可扩 tile 待 llvm-mars 侧定界 | cuda-samples（9_CUDA_Tile 全族 9 例） | dev-cpp | ⏳ 初判不支持（上游 skip；htcc tile 支持度待探针） |
| 22 | 私有内存 4KB/线程 driver 限制（`pri_mem_sz` insmod 参数；内核请求超限时 `cudaErrorMemoryValueTooLarge`） | 驱动 | ③ | driver insmod 参数 `pri_mem_sz=XXX` 可调（运维动作，共享机不擅动）；超限内核诚实豁免 | cuda-samples（interval：需 19KB/线程） | dev-overview | ✅ 死路定界（真机 HCR 报错；driver 配置项） |
| 23 | faiss/gpu 32-lane warp kernel 与 Mars 64-lane warp 架构不兼容：源码构建（GAPS #6 PTX→ROCm C++ 路径）可打通编译/链接/加载并达 kernel 执行，但 warp-32 lane 索引/归约在 64-lane 上**内存越界崩溃**（真机实证 2026-12-25：top-k `l2SelectMinK` kernel `memory violation(0x4)` illegal access / CUDA error 700；warpSize 断言临时放行 64 后触发） | 上游设计/硬件 | ③ | 诚实定界——可用 Mars faiss-gpu 需 warp-64 kernel 重写（项目级工作量，非补丁可达）；GPU 加速替代 = 厂商包（GAPS #13，已验证 4/6 PASS）；源码自建实证价值 = 编译链 / PTX→ROCm C++ 路径打通（`libfaiss_gpu.a` 可构建/链接/加载 + 全索引族符号） | faiss-mars | dev-cpp / dev-libraries | ⬆️ **转支持（真机实证 2026-12-25）**：warp-64 + cooperative_groups 破解——置 `kWarpSize=64` + `WarpShuffles.cuh` 原始 `__shfl_*_sync(0xffffffff,...)`（32 位掩码无法命名 64 lane；双探针实证：原始败 64 / CG 胜 2080）改写为 CG `tiled_partition<64>`，配 LoadStore/PQCodeLoad ROCm C++ + PtxUtils C++ + StandardGpuResources 断言放行 64 → **GpuIndexFlatL2 真机对拍 PASS（maxdist_err 5.7e-6 / 0 不匹配）+ IVFFlat 对拍 PASS（2026-12-26）**；Mars faiss-gpu 源码自建跑通、wheel 已发布（v1.16.1-gpu / v1.10.0）。warp-64 shuffle 须走 cooperative_groups |

## 维护规则

- 新缺口入册：现象 / 根因假设 / 定界证据（真机）/ 影响面 / 规避 → 对应技能缺口节同步；
- 状态流转只经真卡验证（实证闸）；「初判不支持→转支持」记入对应项目 `PORT-HISTORY.md`；
- SDK 升级：main 继续开发，验证完成后切新版本分支 + tag + Release；旧版本分支冻结
  （只修 bug 不新增）；新缺口重新定界，旧结论不自动外推。
