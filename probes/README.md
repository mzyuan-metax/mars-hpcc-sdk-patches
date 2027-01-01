# probes/ —— 边界定界探针（main 开发线）

> 探针 = 缺口最小复现 + 边界定界 + 回归门禁三位一体的真卡取证资产。
> 每个探针对应 GAPS.md 一项缺口；目录名 = `probe-<缺口短名>/`。
> 版本口径同 patches/：main 开发线，验证完成后随 SDK 版本分支冻结快照。

## 探针协议（四步）

1. **最小复现**：把缺口收缩到最小 kernel / TU / 构建单元（剥离项目依赖）；
2. **边界定界矩阵**：变量矩阵隔离（类型 × 维度 × 路径 × 编译选项），逐格记录
   通过/失败——定界「缺口到底在哪一层」（例：htcc `T&&` functor 误编译用
   单层 vs 嵌套 × 有/无右值重载 × viable 性矩阵层隔离）；
3. **真卡取证**：htcc/ht-smi 环境实跑，原始输出落盘（`evidence/` 子目录），
   结论写探针 README（现象/根因/影响面/复现命令）；
4. **回归门禁**：探针脚本化入库——SDK 升级或补丁应用后复跑；
   **缺口消失自动告警「转支持」**（flagtree `diag_transpose_gap.py` 先例：
   xfail 跟踪 + 缺口消失告警，转支持后同步 GAPS.md 与项目 PORT-HISTORY）。

> **元发现（2026-12-25 多探针一致）**：本仓多项 SDK 缺口（int128 / tuple / visibility）**均非
> 最小独立复现可触发**——缺口是**上下文依赖**的（需实际库头文件实例化链 / 特定消费模式），
> 非「原语级不支持」。最小复现探针的价值 = 定界收窄（排除朴素假设）+ 对照基线；**回归门禁
> 须用实际库上下文（或原项目构建），不得以最小复现不触发判定缺口消失**。

## 纪律

- 探针必须可在干净环境一键复现（入口脚本 + 依赖注明）；
- 真机 GPU 测试周期闭环：部署→占用→测试→**释放**（ht-smi 复核 no process found）；
- 抢卡禁止：卡上有外部负载时排队等待；CPU 密集编译限核降优先级。

## 在册探针

| 探针 | 对应缺口 | 形态 | 状态 |
|---|---|---|---|
| `probe-tltrans-store/` | #3 hcTriton tl.trans 独立 store | 诊断脚本（xfail 跟踪 + 缺口消失自动告警转支持） | ✅ 已收编（flagtree 先例） |
| `probe-visibility-propagation/` | #8 htcc visibility 传播 | 最小共享库：hidden preset × namespace 导出宏 × g++/htcc 对比 | ✅ 已建 + 真机取证（**host-only 复现不触发**——定界收窄，真实触发待 CUDA 路径深挖；见包内 README） |
| `probe-int128-expr-matrix/` | #7 htcc __int128 表达式 | 5 格上下文矩阵（类型/运算/转换/迭代器差值/模板实例化）+ 设备格 × htcc/g++ 对照 | ✅ 已建 + 真机取证（**孤立 int128 全格不触发**——定界收窄，真实触发依赖库头实例化链；见包内 README） |
| `probe-asm-constraint-matrix/` | #6 htcc asm 约束面 | r/l/h/f/d × 32/64 位逐格编译定界 | ✅ 已建 + 真机取证（**仅 `r` 识别，l/h/f/d 全拒**——GAPS #6 确认+扩展；指令层噪声独立轴；见包内 README） |
| `probe-tuple-assignment-wall/` | #9 hcThrust tuple 墙 | 4 格 tuple 操作（构造/operator=/zip/traits）× htcc/g++ 对照 | ✅ 已建 + 真机取证（**最小 tuple 操作不触发**——定界收窄，真实触发依赖复杂实例化链；见包内 README） |
| `probe-bf16-tlsum/` | #2 hcTriton bf16 tl.sum | 最小 Triton kernel（bf16 vs fp16 vs fp32 累加规避） | ✅ 已建 + 真机取证（**缺口复现**——bf16 败于 MLIR→LLIR、fp16 正常、规避有效；最小复现即触发；可作回归门禁） |
| `probe-nvjitlink-gap/` | #24 libnvJitLink / nvJitLink.h 缺失 | A 三态基线 + C1/C1b IR 输入面定界 + B shim 真机验证（e2e 链接→加载→执行） | ✅ 已建 + 真机取证（**②段确证可行**——探针 B e2e PASS ×2，2026-12-27；③段终证加固；libNVVM 同族段 C1 判负维持；补丁族互链 `patches/nvjitlink-shim/`；见包内 README） |
| `probe-htkw-queueblock-contention/` | #25 htkwCreateQueueBlock type:21 跨进程争用 → teardown 挂起 | holder/churn 最小复现（剥离 vllm/torch）+ 24 格边界矩阵（争用时机 × 操作类型 × 退出路径 × 设备 × 对端足迹）+ htkw 直调探索 + 挂起现场取证 | ✅ 已建 + 真机取证（**最小复现确证 + 触发边界定界**：自然服务器负载下复现同签名 + 重试收敛行捕获；21+3 格最小对端画像全 CLEAN → 触发需完整服务器足迹；见包内 README + REPORT.md） |
| `probe-noh-device-segfault/` | #26 无可见设备 hctlassExHandleCreate 段错误 | 20 行 C++ 最小复现 + 设备隐藏环境变量变体矩阵（HC/CUDA/HIP/HPCC_VISIBLE_DEVICES） | ✅ 已建 + 真机取证（**复现确证**——`HPCC_VISIBLE_DEVICES=""` → SIGSEGV core，utils.cpp:10 同签名；枚举只认 HPCC_VISIBLE_DEVICES；见包内 README） |

## 计划探针（按 GAPS.md 优先级）

| 探针 | 对应缺口 | 形态 | 状态 |
|---|---|---|---|
| `probe-visibility-propagation/`（CUDA 路径扩展） | #8 真实触发面 | `.cu` target 经 htcc 设备编译链 + P86 原始 CMake 组合最小化 | 待建（host-only 已定界不触发） |
