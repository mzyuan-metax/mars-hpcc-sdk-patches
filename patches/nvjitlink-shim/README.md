# nvjitlink-shim — libnvJitLink.so 平台 shim（补丁族，生产化形态）

> 目标缺口：GAPS.md #24 nvJitLink 段 **②（确证可行）**——平台发行面无
> libnvJitLink / nvJitLink.h（JIT 链接库未发布）。本族以**自研 shim 库**补齐
> nvJitLink API 面：直链平台运行时原生链接面（hcLink/hcrtc 族），官方枚举 +
> 官方符号名，消费方零改动接线。
> **状态：生产化**（Boss item 37 派单，2026-12-27 开工）——在探针 B 真机验证
> （e2e PASS ×2，2026-12-27）基础上完成：安装接线（自动构建+安装进环境）、
> 选项面完整化＋错误码语义化、桩头枚举统一（声明面 + 官方枚举）、消费方接入
> 指南、消费方级验证（探针 D）。幂等 marker 族：**MARS-PATCH-NVJITLINK-SHIM**。

## 族结构

```
nvjitlink-shim/
├── README.md            # 本文件
├── apply_shim.sh        # 生产应用脚本（构建 + 安装态落位 + marker 幂等；
│                        #   .run 安装机制经 install.sh 钩子自动消费）
├── build_shim.sh        # 独立手动构建通道（探针/开发迭代用）
├── src/
│   ├── nvJitLink_shim.h # 转发头（历史名保留；→ 统一声明面单一事实源）
│   └── nvjitlink_shim.c # shim 实现（17 个 nvJitLink* 符号，官方枚举面）
└── work/                # 构建产物（不入库）
```

**声明面单一事实源**：`patches/mars-compat-headers/nvJitLink.h`（统一声明面：
纯声明 + 官方 `nvJitLinkInputType` 枚举，与 shim 配套）；安装态镜像
`include/nvJitLink.h`（仓惯例双份同源）；本族 `src/nvJitLink_shim.h` 仅转发
（相对路径解析，既有探针源零改动）。

探针资产互链：`probes/probe-nvjitlink-gap/`（A 三态基线 / C1/C1b IR 面定界 /
B shim 真机验证全记录 / **D 消费方级验证**——安装接线/find_library/选项面矩阵/
cuSolverDn 回归/librtcx 兼容/安装态 e2e）。

## 安装接线（生产化，块 1）

### 应用机制（补丁应用流程消费形态）

shim **脱手独立手动脚本形态**，接入仓内补丁应用机制双通道：

1. **`.run` 安装机制自动消费（主通道）**：`scripts/templates/install.sh` 在
   payload 安装后执行补丁族钩子——`patches/nvjitlink-shim/apply_shim.sh
   --prefix /opt/hpcc-patches`（preflight 已保证 SDK 在位；gcc 构建于目标机
   完成——shim 绑定目标机 SDK 原生面，**不预编译入仓**）；
2. **手动应用通道**：`bash apply_shim.sh [--prefix DIR] [--hpcc DIR]
   [--build-cpu "taskset -c 0-3 nice -n 10"]`（消费项目构建系统/运维直接接线；
   默认 prefix=`$HPCC_PATCHES_HOME` 或 `/opt/hpcc-patches`，SDK 根自动探测
   env `HPCC`/`HPCC_SDK_DIR` → `/opt/hpcc*` find 自遍历，preflight 同口径）。

### 幂等 marker（MARS-PATCH-NVJITLINK-SHIM）

`apply_shim.sh` 写 **`<prefix>/.MARS-PATCH-NVJITLINK-SHIM`** marker 文件
（沿 `MARS-PATCH-*` 惯例，`cccl-iota-diff/patch_cccl_iota_diff.py` 先例）：
marker 在位且**源指纹**（实现 + 统一声明头 sha256）一致 = 已应用，幂等 SKIP；
源指纹变化（族升级）= 重建覆盖。卸载按 manifest/目录纯净清除（uninstall.sh
删 `$ROOT` 全树，marker 随删，无残留）。

### 库放置路径规范

**独立 `.so` 文件形态不变**（Boss 已确认此形态理由——shim 为直链原生面的
动态库，SONAME=libnvJitLink.so，消费方经 `-lnvJitLink` / dlopen / cmake
find_library 标准消费，无静态库/头库混合形态）：

```
/opt/hpcc-patches/
├── lib/
│   └── libnvJitLink.so       # SONAME=libnvJitLink.so；NEEDED=libhcruntime.so
│                             # （直链原生面，推荐路线）+ libc.so.6；rpath=$SDK/lib
├── include/
│   └── nvJitLink.h           # 统一声明面（apply 安装 / .run payload 镜像）
└── env.sh / profile.d 标记块 # LD_LIBRARY_PATH=$HPCC_PATCHES_HOME/lib 注入
                              # （install.sh 模板 + env.sh 模板，幂等不叠加）
```

仓内 `lib/` 目录 = 安装态库落位（当前仅 `.gitignore` 占位——构建产物不入仓）。
运行期解析：env.sh/profile.d 注入 `LD_LIBRARY_PATH` 后，`-lnvJitLink` 链接产物
与 dlopen（`libnvJitLink.so`）均可达；消费方亦可自建 rpath（探针脚本形态）。

### cmake find_library 集成（验证载体 = cuSolverDn/jitLto cmake 树）

消费方标准接线（安装态布局直连）：

```cmake
# 方式一：CMAKE_PREFIX_PATH 指向安装根（find_library 搜 <prefix>/lib、
#         find_path 搜 <prefix>/include）
find_path(NVJITLINK_INCLUDE_DIR nvJitLink.h)
find_library(NVJITLINK_LIB NAMES nvJitLink)   # NAMES（复数）规范关键字，见下注
target_include_directories(app PRIVATE ${NVJITLINK_INCLUDE_DIR})
target_link_libraries(app PRIVATE ${NVJITLINK_LIB})

# 方式二：单注库路径（cuda-samples 12.9 树 jitLto 上游 CMakeLists 原生形态——
#         find_library(NVJITLINK_LIB NAME nvJitLink PATHS ... ${CMAKE_LIBRARY_PATH})）
# cmake -DCMAKE_LIBRARY_PATH=/opt/hpcc-patches/lib ...
```

> **find_library 关键字坑（真机实测，2026-12-27）**：单数 `NAME` 在
> `CMAKE_PREFIX_PATH` 默认搜索下**不命中**（NAME+prefix=NOTFOUND）；
> `NAMES`（复数）+ prefix / `NAMES`+PATHS / 裸位形式 + prefix 均命中；
> 单数 `NAME` + 显式 `PATHS` 可命中（上游 jitLto CMakeLists 即此形态——
> 可用，但新接线建议 `NAMES`）。实证载体 = 探针 D-2。

实证：探针 D-2（`probes/probe-nvjitlink-gap/scripts/probe_d_findlibrary_cmake.sh`）
——最小载体 find_path/find_library 命中 + 编译链接运行闭环；**cuda-samples 12.9
树 jitLto 上游 CMakeLists 原样载体**（含上游 find_library 行）configure 命中 +
链接命令含 shim（结果见「验证记录」节）。

### sdk 版本分支发布路径（设计；执行按仓惯例，Release=老板人闸）

本族入 `sdk-3.10.2.6` 集成线的发布路径（AGENTS.md §2 发布流程 + 仓内先例
`chore: merge release line into SDK integration branch`）：

1. **前置**：本族真机验证全过（验证记录入本 README）+ 探针套件在目标 SDK 重跑；
2. **PR → main 开发线合并**（人闸=老板；不合并、不自批、不催）；
3. bump `VERSION`（`0.x.0` 递增，sdk-patches 独立版本线；先例
   `chore: bump patch package version for incremental release`）；
4. `SDK_VERSION=<SDK版本> bash scripts/pack.sh` → `.run`（包名编码版本+SDK；
   shim 经 install.sh 钩子随包自动构建安装——`.run` 形态天然携带本族）；
5. 打 tag `v0.x.0`（纯小版本号）+ GitHub Release（标题=tag 名、正文 ≤3 句零
   版本号零厂商标识；资产=`.run` + `.sha256`；**新规：只推 GitHub origin，
   gitee 不推**）；
6. main → `sdk-3.10.2.6` 分支合并（发布合并入集成线）；
7. 族 README / GAPS 记录「fixed in 0.x.0」；消费方按小版本号引用即可。

**人闸注记**：步骤 2/5/6 的合并与 Release 动作属老板人闸环节——本族侧只备好
路径与产物（PR + 验证记录 + 包可打包性），不越闸执行。

## 选项面（生产化，块 2——显式接受/拒绝口径）

`nvJitLinkCreate` 选项字符串解析完整面（官方选项面中平台可承载的子集；
**未列选项 → `NVJITLINK_ERROR_UNRECOGNIZED_OPTION(-24)`**，无静默忽略）：

| 选项 | 口径 | 平台映射/行为 |
|---|---|---|
| `-arch=sm_NN` | 接受（格式校验） | **TargetFromContext 为主**：实际 target 从当前设备语境取（`hcJitOptionTargetFromContext`）；NN 仅格式面记录。**不伪造 NVIDIA arch 映射**——平台无公开显式 target 枚举，hcrtc 原生 arch=[500,1100]、桥 wnvrtc 常量 [80,75,70] 为桥层翻译面（探针 B 清单 3 实测；sm 编号空间与平台 arch 非 1:1，显式映射无公开支撑） |
| `-arch=compute_NN` | 接受（格式校验） | 同上（官方第二种形式；`compute_` 前缀同受支持） |
| `-arch=` 脏值（`smX`/`compute_12ab` 等） | 拒绝 | `UNRECOGNIZED_ARCH(-22)` |
| `-lto` | 接受 | → `hcJitOptionLto=1` 透传。**DE-001 门控口径**：LTOIR 输入仍返回 `LTO_NOT_ENABLED(-14)`——`-lto` 选项本身「接受但无实效面」（探针 B 清单 4 实测：输出与输入同尺度、全链 LTOIR 符号数 0、桥 `-dlto` no-op），如实记录不伪造 LTO 能力 |
| `-O<N>`（N∈[0,3]） | 接受 | → `hcJitOptionOptimizationLevel=N` 透传（平台接受，探针 B 清单 4 实证） |
| `-O<N>` N∉[0,3] | 拒绝 | `NVJITLINK_ERROR_PARAMETER(-4)`（官方区间外） |
| `-Ox`（非数字） | 拒绝 | `UNRECOGNIZED_OPTION(-24)` |
| `-verbose` | 接受 | → `hcJitOptionLogVerbose=1` 透传 |
| `-ftz` | 接受 | → `hcJitOptionFtz=1` 透传（平台选项面在位） |
| `-time` | 接受 | 官方语义=计时入 info log；平台无对应面 → **info log 记录说明**（`[Mars shim] -time accepted; ...`），不伪造计时输出 |
| 其余（`-w`/`-g`/`-lineinfo` 等未列项） | 拒绝 | `UNRECOGNIZED_OPTION(-24)` |

### 错误码语义化（探针 B 实测行为为基线，语义最贴切、不过度设计）

旧口径：`hcSuccess→SUCCESS，其余→INTERNAL`（粗粒度）。生产化映射表：

| 平台错误（hcError_t） | shim 返回（nvJitLinkResult） | 实测基线（探针 B） |
|---|---|---|
| `hcSuccess` | `SUCCESS(0)` | — |
| `hcErrorInvalidValue(1)` | `INVALID_INPUT(-13)` | 选项/数据非法值面 |
| `hcErrorInvalidKernelImage(200)` | `INCORRECT_INPUT_TYPE(-11)` | **真 NV PTX 文本拒绝**（内容嗅探 `GetDataType input data type is unknown`）、**DeviceObject/Object 输入拒绝**（清单 1 实测 hcError 200）——输入类型/内容不被接受，语义最贴切 |
| `hcErrorFileNotFound(301)` | `NOT_FOUND(-5)` | AddFile 文件缺失面 |
| 其余 | `INTERNAL(-12)` | 平台错误码面窄——兜底；不为凑语义过度设计 |

shim 层门控（非平台映射，DE 配方）：

| 面 | 返回 | 依据 |
|---|---|---|
| `AddData/AddFile(LTOIR)` | `LTO_NOT_ENABLED(-14)` | ③ 死路门控（DE-001；LTOIR 生成/消费双端死路） |
| `AddData(NONE/INDEX/ANY)` | `INVALID_INPUT(-13)` | 平台无对应输入类型 |
| `GetLinkedPtx(Size)`/`GetLinkedLTOIR(Size)` | `NOT_FOUND(-5)` | 平台链接器单一镜像输出口（清单 2 实证） |
| NULL handle/参数 | `LIBRARY(-2)`/`NULL_INPUT(-17)` | 入参校验面 |
| 未 Create 即 Add/Complete | `LIBRARY(-2)` | 生命周期面 |
| `GetLinkedCubin*` 未 Complete | `INVALID_INPUT(-13)` | 时序面 |
| 零输入 `Complete` | `SUCCESS(0)` | **平台行为如实透传**（空链接无报错，清单 1 实测；官方语义亦未定义——不额外门控，记录在案） |

`nvJitLinkGetErrorString` 同步覆盖上述码面（LTO_NOT_ENABLED 附平台门控注记）。

## 桩头统一（生产化，块 3）

### 升级内容与双份处置

`nvJitLink.h` 从「inline 桩 + driver CUjit_input 枚举布局」升级为
**「声明面 + 官方 `nvJitLinkInputType` 枚举」**（NONE=0/CUBIN=1/PTX=2/LTOIR=3/
FATBIN=4/OBJECT=5/LIBRARY=6/INDEX=7/ANY=8）+ 官方 `nvJitLinkResult` 负码 +
17 个官方函数声明——与 shim 库逐符号一致（官方 CUDA 12.x API 面）。

**双份处置（查仓惯例定论）**：仓惯例 = `patches/mars-compat-headers/`（族源）
与 `include/`（安装态镜像，`.run` payload → `/opt/hpcc-patches/include/`）**双份
同源、手工同步**（现两份逐字节一致；仓内无自动同步脚本——改动须双写并 diff
核验，探针 D-1 含同源核验项）。本次**两份都改**：单一事实源 =
`patches/mars-compat-headers/nvJitLink.h`，`include/nvJitLink.h` 镜像；shim 族
`src/nvJitLink_shim.h` 降为转发头（既有探针源 `#include "nvJitLink_shim.h"`
零改动）。

### nvJitLinkGetInfo 决定：**不提供（shim 与升级后桩头均移除）**

理由（三条，实证支撑）：

1. **官方面无此函数**（CUDA 12.x nvJitLink API 面核定）——shim 契约 = 官方
   符号面；保留非官方符号会使 shim 与官方面漂移（消费方混用桩头/shim 时
   符号缺失方向不一致）；
2. **librtcx 现树零引用**（真机 grep 核验，26.12 代际 `cudf-mars-work/deps/src/
   librtcx/` 全 src+include）：其 decltype 消费面 = `FOR_EACH_NVJITLINK_FUNC`
   14 函数（Version/Create/Destroy/AddData/AddFile/Complete/GetLinkedCubin
   (Size)/GetLinkedPtx(Size)/GetErrorLog(Size)/GetInfoLog(Size)）——**全官方
   符号，声明面完全满足**；「shim 在位」场景下 decltype 检查成立无需 GetInfo
   （`LibNVJitLink::_load` dlopen 解析同 14 符号）；
3. 旧桩 GetInfo 为「librtcx decltype 历史需求」——现树已无此需求（枚举引用
   面同核验：`NVJITLINK_INPUT_PTX_V1`/`OPTIXIR` 非官方项零引用，移除安全）。

**影响面**：假想「需要 GetInfo」的消费方无现实对应物；如未来平台原生发行面
或新消费方出现该需求，按官方接口提案另行处理（不入本 shim）。

### inline 语义移除的影响面评估（消费方口径）

| 消费方形态 | 旧桩（inline） | 新桩（声明面） |
|---|---|---|
| 纯声明/decltype 消费（librtcx 模式） | 编译过（inline 定义在场） | 编译过（声明满足 decltype）——**行为不变** |
| 直接调用编译（无库链接） | 编译过 + 运行期 `ERROR_LIBRARY(-2)` 显式失败 | **链接期 undefined symbol** 显式失败（前移到链接期，无静默假成功语义不变、失败点前移） |
| 直接调用 + shim 库链接 | 不需库（inline） | **须链接 shim**（`-lnvJitLink`，shim 在 LD_LIBRARY_PATH/rpath 可达）——获得真实 JIT 链接能力 |
| JIT 禁用消费方（LIBCUDF_JIT_ENABLED=false 类） | 不受影响 | **不受影响**（编译级；运行期不触达 JIT 路径——librtcx `initialize()` 不调用则 dlopen 面不执行） |

**librtcx 类桩消费方兼容性核验**（任务口径：JIT 默认禁用不受影响——核验并
记录）：探针 D-4（`probe_d_librtcx_check.sh`）——统一声明面下 librtcx 全 TU
语法检查 + decltype 消费面清单 + 链接级影响面实证（直接调用 TU 无 shim 链接
→ undefined 预期失败；shim 在位 → 链接过）；`patch_librtcx.py` P4a/P4b 守护
链接口径参考（nvJitLink target 链接 `if(TARGET ...)` 守护——平台无此 target
时不链接，声明面消费方由消费项目构建系统按需接线 shim）。核验结果见
「验证记录」节。

**边界记录（JIT 启用场景）**：librtcx `LibNVJitLink::_load` dlopen
`libnvJitLink.so.<major>`（CUDA_VERSION major）→ 回落 `libnvJitLink.so`。
shim 提供无版本 SONAME（`libnvJitLink.so`）——**JIT 禁用默认路径不受影响**；
若未来启用 JIT 路径，需消费方侧补版本符号链接（`libnvJitLink.so.<major>` →
shim）或本族增补版本 SONAME 形态（当前无现实消费，不过度设计，记录在案）。

## 消费方接入指南（生产化，块 4）

### 链接与发现

```bash
# 环境（安装态 /opt/hpcc-patches；.run 安装后 profile.d 自动注入，或手动）
source /opt/hpcc-patches/env.sh   # CPLUS_INCLUDE_PATH/CPATH += include/
                                  # LD_LIBRARY_PATH += lib/
# 编译链接（cu-bridge 编译链或 g++ 直编——shim 为纯 C 库）
htcc app.c -o app -I/opt/hpcc-patches/include -lnvJitLink \
    -L/opt/hpcc-patches/lib -Wl,-rpath,/opt/hpcc-patches/lib
# 或 cmake：见上「cmake find_library 集成」节
```

### 真 NV PTX 输入边界（重要）

- **真 NVIDIA PTX 文本不被平台 JIT 链接器接受**：平台运行期内容嗅探
  （`GetDataType input data type is unknown`）——shim 显式失败
  （`INCORRECT_INPUT_TYPE(-11)`，语义化后口径；旧粗粒度口径 INTERNAL），
  **无静默假成功**；
- **消费方持真 PTX 须先经平台 rtc/AOT 转平台容器形态**，再入 shim 链接面
  （`NVJITLINK_INPUT_PTX` 类型标签 + 平台容器数据——shim 映射
  PTX→`hcJitInputBitcode`，桥先例 `CU_JIT_INPUT_PTX→MC_JIT_INPUT_BITCODE`）；
- **平台容器形态** = 专有头 magic `de c0 17 0b` + 偏移 16 LLVM bitcode magic
  `BC\xc0\xDE`（专有容器包裹 LLVM bitcode 设备 IR；非 PTX 文本、非裸 ELF）；
  平台 JIT 管线的事实输入形态 = rtc 产 bitcode 容器；链接输出镜像可被
  `hcModuleLoadData` 直接加载执行（探针 B e2e 直接证据）。

### LTO 死路指引（DE-001）

- **LTOIR 输入门控行为**：`nvJitLinkAddData/AddFile(NVJITLINK_INPUT_LTOIR)` →
  `NVJITLINK_ERROR_LTO_NOT_ENABLED(-14)`（显式失败，无静默假成功）；
  `nvJitLinkGetLinkedLTOIR(Size)` → `NOT_FOUND(-5)`；
- **`-lto` 选项**：接受但无实效面（平台链接器无 LTO 通道——全链 LTOIR 符号数
  0、`hcJitOptionLto` 接受但输出与输入同尺度、桥 `-dlto` no-op）；
- **jitLto 类消费方口径 = 部分支持 / LTO 死路**（与 GAPS #24 一致）：nvJitLink
  面全解（头+库+链接），LTO 主线死路双端确认（输入生成端 nvrtcGetLTOIR 缺 +
  链接输入端 LTOIR 类型缺）——消费方勿以 shim 在位推断 LTO 能力可用；
- 死路台账：`DO-NOT-EXECUTE.md` DE-001（LTOIR）/DE-002（libNVVM）/DE-004
  （NV PTX 文本/CUBIN 输入消费相邻段）。

### 设备语境前提

`nvJitLinkCreate` 经 TargetFromContext 取当前设备语境 target——**需设备在位**
（无 GPU 会话机上 Create 失败 `INTERNAL`，属环境约束非 shim 缺陷；真机 GPU
在位即可，无需空闲）。

## 验证记录（真机）

### 探针 B（2026-12-27，原型验证——生产化基础）

- **e2e 端到端 PASS ×2**（GPU 段，vecadd 65536 元素）：hcrtc 编译 → 平台 bitcode
  容器 → shim `nvJitLinkAddData` → `Complete` → `GetLinkedCubin` →
  `hcModuleLoadData` → `hcModuleLaunchKernel` → 数值对拍 **mismatches=0 /
  maxerr=0**（精确一致）——「JIT 链接→加载→执行」全链经 shim 打通；
- **cuSolverDn_LinearSolver 回归 PASS**（build 段）：基线 make 树保留
  `-lnvJitLink` 遗留标志 + shim 在位 → cu-bridge 链接 rc=0，产物 NEEDED 经
  ldd 解析到 shim；
- **LTOIR 负门控 PASS**：`AddData(LTOIR)`→`LTO_NOT_ENABLED(-14)`、
  `GetLinkedLTOIR(Size)`/`GetLinkedPtx(Size)`→`NOT_FOUND(-5)`、NONE/INDEX/ANY→
  `INVALID_INPUT(-13)`——无静默假成功；
- **符号面**：17 个 nvJitLink* 符号全导出（注：PROBE_B_REPORT.md 记「18」为
  计数笔误，符号集逐一对核一致——生产化前后符号面零变化实测）；与平台三库
  （运行时兼容库族）nvJitLink* 符号交集 = 空（零冲突实测）；
- 详录：`probes/probe-nvjitlink-gap/evidence/PROBE_B_REPORT.md`。

### 探针 D（生产化消费方级验证，2026-12-27 起）

- **D-1 安装接线**（`probe_d_install_shim.sh`，CPU）：apply_shim.sh 安装 →
  APPLIED；幂等复跑 → SKIP（marker 源指纹）；落位核验（lib/include/marker/
  符号面/SONAME/NEEDED/头同源）；env.sh LD_LIBRARY_PATH 注入幂等。
  **结果：PASS**（真机 2026-12-27——17 符号全导出、SONAME=libnvJitLink.so、
  NEEDED=libhcruntime.so+libc.so.6、统一声明面同源一致、注入幂等不叠加；
  证据 `evidence/install_shim-20261227-145347.log`）
- **D-2 cmake find_library**（`probe_d_findlibrary_cmake.sh`，CPU）：最小载体
  命中+编译链接运行；12.9 树 jitLto 上游 CMakeLists 载体 find_library 命中 +
  链接面定界。
  **结果：PASS**（真机 2026-12-27——载体 A：find_path/find_library 命中
  （CMAKE_PREFIX_PATH 安装态直连）+ 编译链接 + nvJitLinkVersion 运行闭环；
  载体 B（12.9 树 jitLto **上游 CMakeLists 原样**）：find_library 命中断言
  PASS（链接命令含安装态 shim 绝对路径）；构建止步 **nvrtcGetLTOIR 声明缺**
  （桥 nvrtc.h 11.6 代际无 LTOIR API——LTO 死路输入生成端、声明级即止步），
  **nvJitLink 面零失败**（统一声明头解析无碍、shim 全解析）——口径与 GAPS #24
  jitLto「部分支持 / LTO 死路」一致；证据
  `evidence/findlibrary_cmake-20261227-145347.log`）
- **D-3 消费方选项面/错误码矩阵**（`probe_d_consumer_surface.sh`，CPU）：
  选项接受/拒绝 + 错误码语义化 + 门控 + 零输入 Complete + 日志面。
  **结果：ALL PASS（40/40）**（真机 2026-12-27——选项接受面全过
  （sm_/compute_/O 区间/ftz/verbose/time/lto）、拒绝面精确
  （-22/-4/-24）、LTOIR 门控 -14、NONE/INDEX/ANY -13、内容嗅探拒绝
  （真 NV PTX 文本/CUBIN/OBJECT garbage）→ **语义化 INCORRECT_INPUT_TYPE(-11)**
  （旧口径 INTERNAL——语义化生效直接证据）、零输入 Complete SUCCESS（size=0
  平台行为如实）、GetLinkedPtx/LTOIR -5、日志面/-time info 记录全过；
  证据 `evidence/consumer_surface-20261227-145350.log`）
- **D-4 librtcx 兼容核验**（`probe_d_librtcx_check.sh`，编译级）：统一声明面
  全 TU 语法 + decltype 消费面 + 链接级影响面。
  **结果：PASS**（真机 2026-12-27——librtcx 全 TU 语法 OK（统一声明面，
  zstd 依赖补齐）；FOR_EACH_NVJITLINK_FUNC 14 函数全官方符号、
  nvJitLinkGetInfo 引用数=0、非官方枚举（PTX_V1/OPTIXIR）引用=0——GetInfo
  移除依据实证；链接级影响面：直接调用 TU 无 shim 链接 rc=1（undefined
  symbol 显式失败）、shim 在位链接 rc=0；JIT 默认禁用（LIBCUDF_JIT_ENABLED=
  false）口径不受影响——编译级核验在案，证据
  `evidence/librtcx_check-20261227-150017.log`）
- **D-5 cuSolverDn 回归 build+run**（`probe_d_cusolverdn_regression.sh`）：
  build 段 CPU；run 段 GPU 排队。
  **build 段：PASS**（真机 2026-12-27——12.1 make 树 `-lnvJitLink` 遗留标志
  在位 + shim 安装态在位 → make rc=0；产物 NEEDED libnvJitLink.so 经 ldd
  解析到安装态 shim；证据 `evidence/cusolverdn_regression-20261227-150022.log`）。
  **run 段：PASS ×2**（GPU 排队纪律全闭环——cholesky 解算残差
  |b-Ax|=1.28e-13 / 相对残差 3.39e-16，r1=0 r2=0；ht-smi 释放复核无残留、
  NMI 新增 0、nmi-breaker 伴跑零触发；证据
  `evidence/cusolverdn_regression-20261227-150024.log` + run r1/r2 子日志）。
- **D-6 消费方级 e2e（安装态，GPU 段）**（`probe_d_consumer_e2e_gpu.sh`）：
  安装态 shim 全链 e2e + 复跑 ≥2。
  **结果：PASS ×2**（vecadd 65536 元素 mismatches=0 / maxerr=0 精确一致；
  产物 NEEDED libnvJitLink.so 经 ldd 解析到安装态 shim；ht-smi 释放复核无
  残留、NMI 新增 0；证据 `evidence/consumer_e2e_gpu-20261227-150037.log` +
  run r1/r2 子日志）——「JIT 链接→加载→执行」全链经**安装态** shim 打通。

## ③ 死路边界（LTOIR 段，门控配方）

LTOIR/libNVVM 路径为**死路（终证加固，2026-12-27）**：全链 LTOIR 相关符号数 = 0、
hcJitOptionLto 接受但无实效面（输出与输入同尺度、无 LTOIR 输出口）、桥层 `-dlto`
no-op（选项接受、输出不变）、NV PTX 文本被平台内容嗅探拒绝（显式失败）。
shim 按上文门控配方诚实失败，不伪造 LTO 能力。**jitLto 本体口径 = 部分支持 /
LTO 死路**（双端定界：输入生成端 nvrtcGetLTOIR 缺 + 链接输入端 LTOIR 类型缺）。
libNVVM 同族段维持 ③（探针 C1 判负，探针 B 未改其判）。

## ROCm 参照调研（已完成已对照）

ROCm 模式参照调研（Boss item 27-B）已完成并对照：shim 骨架与语义层经探针 B
真机实证一致，无需额外整改；NV PTX 文本/CUBIN 输入消费死路已按 DE-004 入册
（老板 2026-12-27 确认，入册 PR 另行在途）。

## 缺口队列互链

- 台账：GAPS.md #24（双段口径；② 确证可行 / ③ 终证加固）；
- 平台技能缺口队列：`mars-hpcc-cuda-samples` 技能「待验证 / 已知缺口」节
  （jitLto 真缺口 / cuSolverDn make 树遗留标志 / 7_libNVVM 样例）；
- 消费面：cuda-samples（jitLto / cuSolverDn_LinearSolver）、cudf-mars
  （librtcx 兼容桩来源——桩头升级后编译级兼容核验在案，JIT 禁用默认不受影响）；
- 探针：`probes/probe-nvjitlink-gap/`（A/C1/C1b/B/D）。

**探针协议挂接（缺口消失自动告警转支持）**：平台未来发布原生 nvJitLink 发行面时，
`probes/probe-nvjitlink-gap/scripts/` 复跑即告警——本族退役、转支持记录入 GAPS.md
与消费项目 PORT-HISTORY。

## 来源项目与提交

- 缺口消费面：cuda-samples-mars（jitLto 样例编译失败 = 台账真缺口；
  cuSolverDn_LinearSolver make 树遗留 `-lnvJitLink` 标志）；
- shim 原型：探针 B（2026-12-27 真机验证，e2e PASS ×2）——源按族规范入库；
- 生产化细化（安装接线 / 选项面扩展 / 错误码精细化 / 桩头统一升级 / 消费方
  指南 / 消费方级验证）= 本迭代（Boss item 37 派单）。
