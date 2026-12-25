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
| 6 | htcc 内联汇编约束面仅 `r`（32 位整型）；`l`/`h`/`f`/`d` 均 `invalid output constraint` | 编译器本体 | ③ | memcpy / C++ 重解释 / 内建替代（跨项目计数 3）；**指令轴处置方向 = PTX→ROCm C++ 移植替代**（`recipes/ptx-rocm-cxx-substitution.md`，策略登记待指令层定界启动） | flash-moba / apex / autodock-gpu | dev-cpp | ✅ 确认+扩展（探针实证：仅 `r` 识别；指令层 PTX/htcore 不匹配为独立噪声轴） |
| 7 | htcc 设备端不支持 `__int128` 运算表达式 | 编译器本体 | ③ | staged CCCL 补丁（`patches/cccl-iota-diff/`）+ `__HPCCCC__` 门控 + 类型精确 trap | cuml / cudf（2/2） | dev-cpp | ⚠️ 根因精确化：孤立 int128（host+设备）**不触发**——触发在 CCCL `__get_wider_signed`→`counting_iterator::difference_type`=int128→hc_cub for_each `static_cast<size_type>` 链；iota-diff 补丁源头回落有效 |
| 8 | htcc 不传播 `VISIBILITY_PRESET hidden` + namespace 导出宏 | 编译器本体 | ③ | CMake preset 改 default（`recipes/htcc-visibility-preset-fix.md`） | cudf / cuml（2/2） | dev-cpp | ⚠️ 定界收窄：host-only **与最小 CUDA 路径**复现均**不触发**（htcc 两路径均正确传播）——触发器收窄至 cudf 特定 CMake 配置（双 preset + CUDF_EXPORT 复合宏）；待 P86 原始 CMake target 最小化 |
| 9 | hcThrust↔`cuda::std::tuple` 代际二体性墙（87/191 TU） | 库代际 | ①/② | 消费侧手术（路径 A/B：operator() 模板化 / zip 实例化剔除）；供应商升级 CCCL 3.x（路径 C 一次性解锁） | cugraph / cudf | dev-libraries | ✅ 根因精确化：**staged CCCL `cuda::std::tuple` 与 hcThrust zip-ref 跨库类型二体性**（无隐式转换桥接；SDK 自有 thrust::tuple zip-ref→值参转换正常故非 hcThrust 自身缺陷）；W-GV/W-SORTZIP 实证 |
| 10 | hcCUB `TransformReduce` 代际缺口（含 TopK/Find/MergePairs 同族） | 库代际 | ① | 等价手术包 `patches/cccl-transform-reduce/`（Reduce + transform-iterator） | cugraph / cudf | dev-libraries | ✅ 手术包入仓 |
| 11 | cuFile/GDS 全栈缺失（内核模块不可移植） | 硬件/内核 | ③ | kvikio CompatMode POSIX / 本地 IO 路径；死路定界七项核查 | rapidsmpf 勘察 | dev-overview | ✅ 死路定界 |
| 12 | FP8/FP4 硬件执行单元缺失 | 硬件 | ③ | 软件量化语义路径 + 显式 HardwareGapError 门控（禁静默别名） | TE / deep-gemm / sage / sparge | gpu-specs | ✅ 门控口径 |
| 13 | hcFaiss 不在真机 SDK 主发行面 | 发行 | ③ | **双形态并存且厂商包已验证**：厂商 GPU 包 `hpcc-hcfaiss-1.10.0`（真机验证 GPU 4/6 PASS——Flat/IVFFlat/IVFPQ/IVFSQ 与 CPU 逐位一致，HNSW/独立 SQ 无 GPU clone）+ faiss-mars CPU 路线 1.16.1（官方 oracle 100%）；选型口径见 faiss-mars COVERAGE §3.1.1 | faiss-mars / 厂商包 | dev-libraries | ✅ 厂商包验证在案 |

## 维护规则

- 新缺口入册：现象 / 根因假设 / 定界证据（真机）/ 影响面 / 规避 → 对应技能缺口节同步；
- 状态流转只经真卡验证（实证闸）；「初判不支持→转支持」记入对应项目 `PORT-HISTORY.md`；
- SDK 升级：main 继续开发，验证完成后切新版本分支 + tag + Release；旧版本分支冻结
  （只修 bug 不新增）；新缺口重新定界，旧结论不自动外推。
