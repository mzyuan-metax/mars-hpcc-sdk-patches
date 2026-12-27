# nvjitlink-shim — libnvJitLink.so 平台 shim（补丁族，提案级入库）

> 目标缺口：GAPS.md #24 nvJitLink 段 **②（确证可行）**——平台发行面无
> libnvJitLink / nvJitLink.h（JIT 链接库未发布）。本族以**自研 shim 库**补齐
> nvJitLink API 面：直链平台运行时原生链接面（hcLink/hcrtc 族），官方枚举 +
> 官方符号名，消费方零改动接线。
> **状态：提案级入库**——探针 B 真机验证已过（e2e PASS ×2，2026-12-27），
> 生产化细化（安装接线 / 完整选项面 / 错误码精细映射）属后续迭代。

## 族结构

```
nvjitlink-shim/
├── README.md            # 本文件
├── build_shim.sh        # 构建脚本（幂等：覆盖式构建；安装 marker 设计见下）
├── src/
│   ├── nvJitLink_shim.h # 官方枚举头（nvJitLinkInputType/nvJitLinkResult 官方值序）
│   └── nvjitlink_shim.c # shim 实现（18 个 nvJitLink* 符号）
└── work/                # 构建产物（不入库）
```

探针资产互链：`probes/probe-nvjitlink-gap/`（A 三态基线 / C1/C1b IR 面定界 /
B shim 真机验证全记录）。

## 应用方法与幂等 marker（设计）

1. **构建**：`HPCC=/opt/hpcc bash build_shim.sh` → `work/libnvJitLink.so`
   （SONAME=libnvJitLink.so，NEEDED=libhcruntime.so——直链原生面，推荐路线）；
2. **安装**（生产化细化项）：装入 `/opt/hpcc-patches` 安装态布局（`lib/` + 兼容头），
   写 **`MARS-PATCH-NVJITLINK-SHIM` marker 文件**（沿 `MARS-PATCH-*` 惯例，
   `cccl-iota-diff/patch_cccl_iota_diff.py` 先例）防重入：marker 在位 = 已应用，
   apply 幂等跳过；卸载按 manifest 纯净清除；
3. **消费方接线**：include 路径给 `nvJitLink_shim.h`（或升级后的桩头，见「已知
   统一项」）+ 链接 `-lnvJitLink`（shim 在 LD_LIBRARY_PATH / rpath 可达）；
   cmake `find_library(NAME nvJitLink)` 可命中（cuSolverDn 回归实证）。

**探针协议挂接（缺口消失自动告警转支持）**：平台未来发布原生 nvJitLink 发行面时，
`probes/probe-nvjitlink-gap/scripts/` 复跑即告警——本族退役、转支持记录入 GAPS.md
与消费项目 PORT-HISTORY。

## 验证记录（真机，2026-12-27，探针 B）

- **e2e 端到端 PASS ×2**（GPU 段，vecadd 65536 元素）：hcrtc 编译 → 平台 bitcode
  容器 → shim `nvJitLinkAddData` → `Complete` → `GetLinkedCubin` →
  `hcModuleLoadData` → `hcModuleLaunchKernel` → 数值对拍 **mismatches=0 /
  maxerr=0**（精确一致）——「JIT 链接→加载→执行」全链经 shim 打通；
- **cuSolverDn_LinearSolver 回归 PASS**：基线 make 树保留 `-lnvJitLink` 遗留标志 +
  shim 在位 → cu-bridge 链接 rc=0，产物 NEEDED 经 ldd 解析到 shim；
- **LTOIR 负门控 PASS**：`AddData(LTOIR)`→`LTO_NOT_ENABLED(-14)`、
  `GetLinkedLTOIR(Size)`/`GetLinkedPtx(Size)`→`NOT_FOUND(-5)`、NONE/INDEX/ANY→
  `INVALID_INPUT(-13)`——无静默假成功；
- **符号面**：18 个 nvJitLink* 符号全导出；与平台三库（运行时兼容库族）
  nvJitLink* 符号交集 = 空（零冲突实测）；
- 详录：`probes/probe-nvjitlink-gap/evidence/PROBE_B_REPORT.md`。

## 映射表（官方 → 平台，探针 B 核定定稿）

| nvJitLink | 平台映射 | 备注 |
|---|---|---|
| Create | hcLinkCreate | `-arch=sm_NN` 格式校验→TargetFromContext；`-lto`→hcJitOptionLto；`-verbose`→hcJitOptionLogVerbose；`-time`/`-O<N>` 接受（平台无对应/暂不透传）；未知→UNRECOGNIZED_OPTION；Error/InfoLogBuffer(+Size) 必注入 |
| AddData/AddFile | hcLinkAddData/AddFile | CUBIN→DeviceObject、PTX→Bitcode、FATBIN→Fatbinary、OBJECT→Object、LIBRARY→Library；**LTOIR→LTO_NOT_ENABLED 门控（③ 配方）**；NONE/INDEX/ANY→INVALID_INPUT 门控 |
| Complete | hcLinkComplete | 输出缓存供 GetLinkedCubin*；幂等 |
| GetLinkedCubin(Size) | Complete 缓存 | 未 Complete→INVALID_INPUT |
| GetErrorLog(Size)/GetInfoLog(Size) | log 缓冲捕获回放 | — |
| GetLinkedPtx(Size)/GetLinkedLTOIR(Size) | **NOT_FOUND 门控** | 平台链接器单一镜像输出口 |
| Version | hcrtcVersion | 返回平台 rtc 版本（NVIDIA CUDA 版本语义不适用——如实记录不伪造） |
| Destroy | hcLinkDestroy | — |
| 错误映射 | hcSuccess→SUCCESS，其余→INTERNAL | 粗粒度映射（平台错误码面窄） |

## ③ 死路边界（LTOIR 段，门控配方）

LTOIR/libNVVM 路径为**死路（终证加固，2026-12-27）**：全链 LTOIR 相关符号数 = 0、
hcJitOptionLto 接受但无实效面（输出与输入同尺度、无 LTOIR 输出口）、桥层 `-dlto`
no-op（选项接受、输出不变）、NV PTX 文本被平台内容嗅探拒绝（显式失败）。
shim 按上表门控配方诚实失败，不伪造 LTO 能力。**jitLto 本体口径 = 部分支持 /
LTO 死路**（双端定界：输入生成端 nvrtcGetLTOIR 缺 + 链接输入端 LTOIR 类型缺）。
libNVVM 同族段维持 ③（探针 C1 判负，探针 B 未改其判）。

## 已知统一项（入库形态建议）

1. **桩头枚举与 shim 官方枚举不一致**：现有桩头 `patches/mars-compat-headers/nvJitLink.h`
   的 `nvJitLinkInputType` 为 driver CUjit_input 布局（PTX=0/PTX_V1=1/CUBIN=2/…），
   与官方值序（NONE=0/CUBIN=1/PTX=2/…/INDEX=7/ANY=8）不符。shim 用官方值序；
   桩语境（inline、值仅比较）无功能影响，但**消费方混用桩头 + shim 库会枚举错位**。
   **建议（后续修订）**：桩头升级为「声明面 + 官方枚举」与 shim 配套；
   librtcx 类「桩头 + JIT 禁用」消费方不受影响（继续走桩）；
2. **nvJitLinkGetInfo**：桩特有（librtcx decltype 需求）——**shim 不提供**
   （官方面无此函数）；需要该符号的消费方继续走桩头路径；
3. 桩为 inline 定义（无需库）、shim 为声明 + 库实现——两种消费形态并存，
   选型按消费方是否需要真实 JIT 链接能力定界。

## 消费方文档口径（重要）

- **真 NV PTX 文本不被平台接受**：平台 JIT 链接器运行期内容嗅探
  （`GetDataType input data type is unknown`）——真 PTX 文本输入被拒绝，
  shim 显式失败（INTERNAL），**无静默假成功**；
- **消费方持真 PTX 须先经平台 rtc/AOT 转平台容器形态**，再入 shim 链接面；
- **平台容器形态** = 专有头 magic `de c0 17 0b` + 偏移 16 LLVM bitcode magic
  `BC\xc0\xDE`（专有容器包裹 LLVM bitcode，设备 IR；非 PTX 文本、非裸 ELF）；
  平台 JIT 管线的事实输入形态 = rtc 产 bitcode 容器；链接输出镜像可被
  `hcModuleLoadData` 直接加载执行（e2e 直接证据）。

## ROCm 参照调研（已完成已对照）

ROCm 模式参照调研（Boss item 27-B）已完成并对照：shim 骨架与语义层经探针 B
真机实证一致，无需额外整改；NV PTX 文本/CUBIN 输入消费死路已按 DE-004 入册
（老板 2026-12-27 确认，入册 PR 另行在途）。

## 缺口队列互链

- 台账：GAPS.md #24（双段口径；② 确证可行 / ③ 终证加固）；
- 平台技能缺口队列：`mars-hpcc-cuda-samples` 技能「待验证 / 已知缺口」节
  （jitLto 真缺口 / cuSolverDn make 树遗留标志 / 7_libNVVM 样例）；
- 消费面：cuda-samples（jitLto / cuSolverDn_LinearSolver）、cudf-mars
  （librtcx 兼容桩来源——继续走桩头路径，不受本族影响）；
- 探针：`probes/probe-nvjitlink-gap/`。

## 来源项目与提交

- 缺口消费面：cuda-samples-mars（jitLto 样例编译失败 = 台账真缺口；
  cuSolverDn_LinearSolver make 树遗留 `-lnvJitLink` 标志）；
- shim 原型：探针 B（2026-12-27 真机验证，e2e PASS ×2）——本族源 = 探针 B
  原型按族规范入库（提案级）；
- 生产化细化（安装接线 / 选项面扩展 / 错误码精细化 / 桩头统一升级）= 后续修订。
