# 阶段 2 第二批报告：探针 B（libnvJitLink.so shim 原型，真机验证）

执行环境：真机（密钥 ssh，无 sudo 未用）；SDK /opt/hpcc → /opt/hpcc-3.10.2，Version.txt=3.10.2.6（与本地校准一致）。NMI 基线 baseline_err_count=0（当前 boot，干净）、无 fired 标记。GPU 段曾被自家 sglang wave-2 占用（PID 157200/157201）——排队 24 分钟后释放，e2e 已完成（§3，PASS ×2）。

## ① shim 实现摘要

**构建**（真机 gcc 11.4，taskset -c 0-3 nice -n 10 限核；源码 scratch 区 → rsync 真机）：
- `libnvJitLink.so`：**18 个 nvJitLink* 符号**全导出（9 核心面 + AddFile/InfoLog 对/GetLinkedPtx(Size)/GetLinkedLTOIR(Size)/GetErrorString）；**SONAME=libnvJitLink.so**、NEEDED=libhcruntime.so（直链原生面，推荐路线落地）+ libc.so.6；
- **官方枚举落地**：nvJitLinkInputType 官方值序（NONE=0/CUBIN=1/PTX=2/LTOIR=3/FATBIN=4/OBJECT=5/LIBRARY=6/INDEX=7/ANY=8）；nvJitLinkResult 官方负码；**不复用本仓桩旧枚举**（桩=driver CUjit_input 布局，冲突点报告见下）；
- **与 cu-bridge 零符号冲突（真机实测）**：libruntime_cu/libsymbol_cu/libhcruntime 三库 nvJitLink* 符号数=0；shim 符号集与三库导出集交集=空；
- **cmake find_library(NAME nvJitLink) 可命中**：cuSolverDn 回归实证（§4）。

**与桩声明面的冲突点（以官方语义为准）**：
1. 桩枚举 nvJitLinkInputType 值序与官方不符（桩 PTX=0/PTX_V1=1/CUBIN=2/…/OPTIXIR=6；官方 NONE=0/CUBIN=1/PTX=2/…/INDEX=7）——shim 用官方值序；桩语境（inline、值仅比较）无功能影响，但**消费方若混用桩头+shim 库会枚举错位**——阶段 3 入库须统一（建议桩头升级为「声明面 + 官方枚举」与 shim 配套）；
2. 桩为 inline 定义（无需库），shim 为声明 + 库实现——librtcx 类「桩头 + JIT 禁用」消费方不受影响（继续走桩）；
3. 桩含官方不存在的 nvJitLinkGetInfo（librtcx decltype 需求）——shim 不提供（官方面无此函数）。

**映射表（官方 → 平台）**：

| nvJitLink | 平台映射 | 备注 |
|---|---|---|
| Create | hcLinkCreate | 选项解析：-arch=sm_NN 格式校验→TargetFromContext（清单 3）；-lto→hcJitOptionLto；-verbose→hcJitOptionLogVerbose；-time/-O<N> 接受（平台无对应/暂不透传）；未知→UNRECOGNIZED_OPTION；Error/InfoLogBuffer(+Size) 必注入 |
| AddData/AddFile | hcLinkAddData/AddFile | 类型映射：CUBIN→DeviceObject、PTX→Bitcode、FATBIN→Fatbinary、OBJECT→Object、LIBRARY→Library；**LTOIR→LTO_NOT_ENABLED 门控（③ 配方）**；NONE/INDEX/ANY→INVALID_INPUT 门控 |
| Complete | hcLinkComplete | 输出缓存供 GetLinkedCubin*；幂等 |
| GetLinkedCubin(Size) | Complete 缓存 | 未 Complete→INVALID_INPUT |
| GetErrorLog(Size)/GetInfoLog(Size) | log 缓冲捕获回放 | — |
| GetLinkedPtx(Size)/GetLinkedLTOIR(Size) | **NOT_FOUND 门控** | 平台链接器单一镜像输出口（§2 清单 2 实证） |
| Version | hcrtcVersion | 返回 1.0（平台 rtc 版本；NVIDIA CUDA 版本语义不适用——如实记录不伪造） |
| Destroy | hcLinkDestroy | — |
| 错误映射 | hcSuccess→SUCCESS，其余→INTERNAL | 粗粒度映射（平台错误码面窄；文档记录） |

## ② 运行期语义复核清单 1–5 逐项结论（证据等级：真机实测）

**清单 1 — hcLinkCreate/AddData/Complete 接受面**：
- hcLinkCreate：空选项 / log 缓冲选项 / TargetFromContext=1（无上下文）均成功；
- **AddData 接受面 = 平台 bitcode 容器**（rtc 输出、SDK kernellib.bc）：类型标签 Bitcode/Fatbinary/Library 宽宽容纳（AddData 成功），DeviceObject/Object 拒绝（hcError 200）；
- **NVIDIA PTX 文本：全类型拒绝**——运行期内容嗅探（`GetDataType input data type is unknown`），平台 JIT 链接器**不吃 NVIDIA PTX 文本**；garbage 数据全类型拒绝（内容嗅探成立）；
- Complete：对已接纳输入成功；**零输入也成功**（空链接，无报错——记录在案）。
- 含义：shim 的 NVJITLINK_INPUT_PTX→Bitcode 映射下，真 NV PTX 文本输入会显式失败（INTERNAL，无静默假成功）；平台 JIT 管线的事实输入形态 = rtc 产 bitcode 容器（cupy JIT 9/9 同路径实证）。

**清单 2 —「bitcode」输出口语义（直接证据，magic_probe 取证）**：
- **容器格式**：rtc 输出 / SDK kernellib.bc 输入 / hcLinkComplete 输出**同构容器**——头 4 字节 magic `de c0 17 0b`（平台专有），**偏移 16 = `42 43 c0 de`（BC\xc0\xDE，真 LLVM bitcode magic）**——即「bitcode」= 平台专有容器包裹 LLVM bitcode（设备 IR，target triple htc-mars-hpcchca）；**非 PTX 文本、非裸 ELF**（头部层面）；
- 链接行为：kernellib.bc（10939520B）→ 输出 3632368B（真实链接/编译发生）；单 rtc 输入（7664B）→ 输出 7664B（单输入≈直通尺度）；
- 可加载性：cupy JIT 9/9 经模块加载器消费同构容器（间接证据）；**链接输出镜像的 hcModuleLoadData 直接证据 = e2e GPU 段**（§3）。

**清单 3 — hcJitOptionTarget 取值面与 -arch 映射**：
- 头文件无公开 target 值枚举；**TargetFromContext 路径成立**（Create 无上下文即成功，链接期从当前设备取 target）；
- **hcrtc 原生支持 arch = [500, 1100]**（hcrtcGetSupportedArchs 实测）——非 NVIDIA sm 编号；桥 wnvrtc supportedArchs 常量 [80,75,70] 与原生面不一致（桥层翻译面，记录）；
- shim 映射定稿：-arch=sm_NN 仅格式校验（非法→UNRECOGNIZED_ARCH），实际 target 走 TargetFromContext（单平台设备语境等价；显式 sm_NN→htcore 映射无公开枚举支撑，不伪造）。

**清单 4 — hcJitOptionLto 实际行为（LTOIR 死路唯一残望核查）**：
- Create(Lto=1, OptimizationLevel=3) 成功、AddData(Bitcode, rtc) 成功、Complete 成功——**选项被接纳、无报错**；
- 但输出与输入同尺度（7680B→7680B），**无可观测 LTO 行为**；runtime API 面无 LTOIR 输出 getter；桥+runtime 全链 **LTOIR 相关符号数 = 0**（nm 实测）；
- 结论：Lto 开关 = 接受但无实效面；**LTOIR 路径 ③ 死路维持终证**（残望核查完毕：无 LTO 通道证据）。

**清单 5 — wnvrtc -dlto 支持面探测**：
- wnvrtcVersion = 11.6（桥 11.6 代际口径一致）；
- **-dlto 与 -dlto+--relocatable-device-code=true 均被接受（编译 rc=0，无报错）**；
- 但 GetPTX/GetCUBIN/GetNVVM 三口径返回**同一 7680B 容器**（桥内同映射 mcrtcGetBitcode）——**-dlto 在桥层是 no-op（选项接受、输出不变），无独立 LTOIR 通道**；
- cupy getLTOIR 现状不变：被 11060 版本门拒（且桥无 LTOIR 符号，双重不可用）。

## ③ 端到端最小用例（GPU 段）——**PASS ×2（复跑达标）**

- 用例：e2e_minimal（hcrtc 编译 vecadd → bitcode 容器 → shim nvJitLinkAddData(PTX 类型标签) → Complete → GetLinkedCubin → **hcModuleLoadData → hcModuleGetFunction("vecadd") → hcModuleLaunchKernel → 数值对拍**，65536 元素，容差 1e-3）；
- 排队口径：驱动脚本自 11:25:22 UTC 起 ht-smi Process 段轮询（state 文件不可信口径）——GPU 0 被 sglang wave-2（PID 157200）占用 **97 轮 / 约 24 分钟**，11:49:40 UTC 释放（第 98 轮判空闲）后自动开跑；
- **结果（gpu-run -g 1 排队 + HPCC_VISIBLE_DEVICES=0 钉卡 + devnum=0 传参 + nmi-breaker 伴跑）**：
  - r1：`device=0 CC=10.0`；rtc bitcode 7680B → linked cubin 7680B → 加载执行 → **n=65536 mismatches=0 maxerr=0.000e+00**（精确一致，c[0]=16384.0000=期望值）→ RESULT: PASS，gpu-run rc=0；
  - r2（复跑）：同结果 PASS（复跑 ≥2 达标）；
- 纪律闭环：毕 ht-smi 释放复核 GPU 0 Process 段无残留 PID；NMI baseline=0 → now=0（新增 0）；nmi-breaker 伴跑零触发；无 pkill -f；
- **语义定论**：shim 链接输出镜像（平台容器形态）**可被 hcModuleLoadData 直接加载并执行**——「JIT 链接→加载→执行」全链经 shim 打通；同时直接证实清单 2 容器可加载性（此前 cupy JIT 仅间接证据）。

## ④ LTOIR 负门控 + cuSolverDn 回归 + wnvrtc -dlto

- **LTOIR 负门控（B-4，CPU）：RESULT PASS**——AddData(LTOIR)→-14（LTO_NOT_ENABLED）、GetLinkedLTOIR(Size)/GetLinkedPtx(Size)→-5（NOT_FOUND）、NONE/INDEX/ANY 输入→-13（INVALID_INPUT）、Version→1.0；**无静默假成功**；真 NV PTX 文本输入→-12（INTERNAL，内容嗅探拒绝，显式失败）。
- **cuSolverDn_LinearSolver 回归（B-5，CPU）：PASS**——12.1 基线 make 树（Makefile 保留 `-lcusolver -lnvJitLink -lcublas -lcusparse`）+ shim 在位（EXTRA_LDFLAGS=-L<shim>）→ cu-bridge 链接 rc=0；产物 ELF 在位、**NEEDED libnvJitLink.so 经 ldd 解析到 shim**；回归后 make clean（cs-mars 树纯净）。run 段按台账口径豁免（-mars 分支移除标志版已实证 build+run 双 pass，2026-12-27）——本回归证明「标志恢复 + shim 在位 → 链接过」。
- **wnvrtc -dlto 探测（B-6）**：见 §2 清单 5——选项接受、输出不变、无 LTOIR 通道。

## ⑤ 可复跑脚本路径

入库形态（本 PR，提案级）：
- shim 源：`patches/nvjitlink-shim/src/`（nvJitLink_shim.h 官方枚举头、nvjitlink_shim.c 实现）
- 探针源码：`probes/probe-nvjitlink-gap/src/`（semantics_probe.c 清单 1–4 矩阵、magic_probe.c 容器取证、ltoir_gate_test.c B-4、wnvrtc_dlto_probe.c B-6、e2e_minimal.c B-3 GPU 段）
- 可复跑脚本：`probes/probe-nvjitlink-gap/scripts/`（probe_b_build.sh 真机构建 taskset+nice、probe_b_run_cpu_probes.sh CPU 运行器 4 步、probe_b_run_cusolverdn_regression.sh B-5、probe_b_run_e2e_gpu.sh B-3 GPU 段排队驱动）
- 原始日志（cpu_probes-20261227-112324.log、magic_probe-*.log、cusolverdn_regression-20261227-112644.log、e2e_driver.log + e2e_gpu-20261227-112522.log + e2e_run_r1/r2_20261227-112522.log——GPU 段全记录：排队 97 轮 → 释放 → PASS ×2 → 释放复核 → NMI 复核）留存真机镜像目录（同构布局；work/ 含构建产物），按「选择性入库或路径引用」口径以路径引用，不入本仓。

## ⑥ 对 GAPS #24 双段口径 ② 段终判的影响

- **② 段（shim 自研源码线可修）：条件可行 → 全确证（真机实测，含 e2e 端到端）**——shim 构建/符号面/SONAME/零冲突/find_library 命中/链接回归全过；语义面完整定界（接受面=平台 bitcode 容器、容器格式=专有容器包 LLVM bitcode、LTO/LTOIR 全死路、日志面可用）；**e2e 端到端 PASS ×2（链接→加载→执行→数值精确一致）**——「PTX/bitcode 链接→加载→执行」主线验收口径达成；
- **③ 段（LTOIR/libNVVM 死路）：终证加固**——全链 LTOIR 符号数 0、Lto 开关无实效面、-dlto 桥层 no-op、NV PTX 文本内容嗅探拒绝；libNVVM ③ 维持（第一批 C1 判拒绝）；
- **jitLto 本体定界（按验收口径：部分支持/LTO 死路）**：shim 在位后 nvJitLink 面全解（头+库），但 nvrtcGetLTOIR 侧仍缺（桥无 LTOIR 生成面）→ LTOIR 输入无法产生，jitLto 不全绿属预期（LTO 死路双端确认：输入生成端 + 链接输入端）；
- 台账落库（双段口径更新）按裁决留阶段 3。

## ⑦ 遗留 / 受阻项

1. 真 NV PTX 文本输入不被平台接受（内容嗅探）——shim 显式失败（INTERNAL），无静默假成功；消费方若持真 PTX 需先经平台 rtc/AOT 转容器形态（文档口径，阶段 3 写入族 README）；
2. hcrtc arch [500,1100] 与桥 wnvrtc [80,75,70] 的代际对应关系未深究（不阻塞 shim；记录待平台技能反哺）；
3. 零输入 Complete 成功（空链接无报错）——平台行为记录，shim 不额外门控（官方语义亦未定义）；
4. 桩头枚举与 shim 官方枚举不一致（§① 冲突点 1）——阶段 3 入库须统一（建议桩头升级声明面 + 官方枚举与 shim 配套），当前 librtcx 类桩消费方不受影响；
5. 无 sudo 需求未触发（全程用户态）；GPU 段排队/释放/NMI 纪律全闭环，无受阻项。