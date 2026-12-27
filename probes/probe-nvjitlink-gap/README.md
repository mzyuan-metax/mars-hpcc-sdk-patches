# probe-nvjitlink-gap — libnvJitLink / nvJitLink.h 缺失定界探针（GAPS #24）

> 对应缺口：GAPS.md #24（libnvJitLink / nvJitLink.h 缺失，发行面；与 libNVVM 系列同族）。
> 四批探针：A（现状三态基线）→ C1/C1b（htcc IR 输入面定界，libNVVM 同族段判负依据）
> → B（libnvJitLink.so shim 真机验证，② 段终判 + ③ 段终证加固）
> → **D（生产化消费方级验证：安装接线 / cmake find_library / 选项面与错误码矩阵 /
> librtcx 兼容 / cuSolverDn 回归 build+run / 安装态 e2e）**。
> 补丁族互链：`patches/nvjitlink-shim/`（shim 源，生产化形态——apply_shim.sh
> 安装接线 + 统一声明面桩头配套）。

## 探针协议四步映射

| 协议步骤 | 本探针落点 |
|---|---|
| 1. 最小复现 | 探针 A：`src/probe_a_consumer.cpp`（jitLto 样例族 nvJitLink 调用子集，纯 host）× 三态（无头桩 / 头桩在位 / inline 桩不链接） |
| 2. 边界定界矩阵 | 探针 C1/C1b：`.ll`/`.bc`/SDK kernellib.bc × 默认/`-x ir`/`-hpcc-device-input`/`-input-is-device`/设备编译选项逐格；探针 B 运行期语义复核清单 1–5（接受面/容器格式/target 面/Lto 开关/-dlto） |
| 3. 真卡取证 | 探针 B GPU 段：e2e_minimal（rtc 编译 → shim 链接 → 加载 → 执行 → 数值对拍，65536 元素）PASS ×2；原始日志 `evidence/`（B 批全记录以路径引用留存真机镜像，见 `evidence/PROBE_B_REPORT.md` §⑤） |
| 4. 回归门禁 | `scripts/` 全部可复跑；SDK 升级或补丁应用后复跑——**缺口消失（平台发布原生 nvJitLink 发行面）自动告警「转支持」**，届时 shim 族退役、本探针转回归基线。探针 D = 生产化回归门禁（安装接线 + 消费方级验证可复跑） |

## 结论摘要（证据等级：真机实测，2026-12-27）

- **探针 A（CPU-only 三态基线）**：无头桩 = 编译失败 `nvJitLink.h not found`（复现台账）；
  头桩在位 = `-lnvJitLink` 链接 htcc/g++/cucc 三口径全败（cu-bridge conf.json 直通实证）；
  inline 桩 = 运行期逐调用显式 `ERROR_LIBRARY(-2)`，无静默假成功。
- **探针 C1/C1b（htcc IR 输入面）**：拒绝——`.ll`/`.bc` 默认输入走 host 路径（设备 triple 被
  重写）、SDK 设备 triple kernellib.bc 崩后端、`-fatbc`/`-device-bc` 对 IR 静默无产物
  （对照组 `-x hpcc` × `-fatbc` 正常出产物）、`-hpcc-device-input` 对 IR 出 ARCv3 回退桩；
  device-lib 注入槽消费 `.bc` 但 NVVM 约定 IR 函数 0 存活（平台约定 = `marsgpu_kernel`
  calling convention + `addrspace(1)` + `llvm.htc.*` 内建）→ **libNVVM 同族段 ③ 判负维持**。
- **探针 B（shim 真机验证）**：② 段 **确证可行**——e2e 端到端 PASS ×2（vecadd 65536 元素
  mismatches=0 / maxerr=0 精确一致）；③ 段 **终证加固**（全链 LTOIR 符号数 0、hcJitOptionLto
  接受但无实效面、wnvrtc -dlto 桥层 no-op、NV PTX 文本内容嗅探拒绝显式失败）；
  jitLto 本体口径 = **部分支持 / LTO 死路**（双端定界：输入生成端 nvrtcGetLTOIR 缺 +
  链接输入端 LTOIR 类型缺）。详录 `evidence/PROBE_B_REPORT.md`。
- **探针 D（生产化消费方级验证）**：安装接线（apply_shim.sh 幂等 + marker +
  落位核验）、cmake find_library（最小载体 + 12.9 树 jitLto 上游 CMakeLists
  载体）、消费方选项面/错误码矩阵（consumer_surface）、librtcx 桩消费方兼容
  （统一声明面语法 + 链接级影响面）、cuSolverDn 回归（build+run）、安装态 e2e
  （GPU 段）。结果入族 README「验证记录」节与 `evidence/`。

## 复跑方法

```bash
# 探针 A / C1 / C1b（CPU-only，不占 GPU）
bash scripts/probe_a_nvjitlink_baseline.sh
bash scripts/probe_c1_htcc_ir_input.sh
bash scripts/probe_c1b_device_lib_injection.sh

# 探针 B（先构建，再 CPU 侧；GPU 段须真机排队纪律，见脚本头注）
bash scripts/probe_b_build.sh
bash scripts/probe_b_run_cpu_probes.sh
bash scripts/probe_b_run_e2e_gpu.sh 0        # GPU 段（ht-smi 空闲确认 + nmi-breaker 伴跑）
CS_MARS_TREE=<cuSolverDn 源码树> CS_MARS_ENV=<env.sh> \
  bash scripts/probe_b_run_cusolverdn_regression.sh   # B-5 回归（可选）

# 探针 D（生产化消费方级验证；D-1/D-2/D-3/D-4 CPU-only，D-5 run 段与 D-6 GPU 排队纪律）
bash scripts/probe_d_install_shim.sh        # D-1 安装接线 + marker 幂等 + 落位核验
bash scripts/probe_d_findlibrary_cmake.sh   # D-2 cmake find_library（最小载体 + jitLto 12.9 载体）
bash scripts/probe_d_consumer_surface.sh    # D-3 消费方选项面/错误码矩阵（CPU）
bash scripts/probe_d_librtcx_check.sh       # D-4 librtcx 桩消费方兼容（编译级）
bash scripts/probe_d_cusolverdn_regression.sh build   # D-5 build 段（CPU）
bash scripts/probe_d_cusolverdn_regression.sh run 0    # D-5 run 段（GPU 排队；0=设备号）
bash scripts/probe_d_consumer_e2e_gpu.sh 0              # D-6 安装态 e2e（GPU 排队）
```

环境变量：`HPCC`（SDK 根，默认 `/opt/hpcc`）、`HTCC`/`LLVMAS`/`NM`（工具路径覆盖）、
`PROBE_WORK`（产物目录，默认 `work/`，不入库）、`PROBE_CPU`/`BUILD_CPU`（限核前缀）、
`GPU_RUN`/`NMI_BREAKER`/`NMI_FIRED`（GPU 段工具路径）、
`SHIM_INSTALL_PREFIX`（探针 D staging 安装根，默认 `$PROBE_WORK/shim-install`）、
`CS_MARS_TREE`/`CS_MARS_ENV`/`CS_129_TREE`/`CUDF_WORK`（消费方树路径）。

## 目录

- `scripts/`——可复跑脚本（probe_a / probe_c1 / probe_c1b / probe_b 构建与运行器 /
  probe_d 生产化消费方级验证系列）；
- `src/`——探针源码与 fixture（probe_a_consumer.cpp、dev_kernel.cpp、probe_c_min.ll、
  semantics_probe.c、magic_probe.c、ltoir_gate_test.c、wnvrtc_dlto_probe.c、e2e_minimal.c、
  consumer_surface.c、cmake_findlib/）；
- `evidence/`——原始日志（probe_a / probe_c1 / probe_c1b / **probe_d 生产化验证系列**
  （install_shim / findlibrary_cmake / consumer_surface / librtcx_check /
  cusolverdn_regression build+run / consumer_e2e_gpu——脱敏口径：绝对本地路径
  以 `<repo>`/`<home>` 占位）入库；probe_b 报告入库、
  全记录日志路径引用）+ `PROBE_B_REPORT.md`（探针 B 终判报告，已脱敏）；
- `work/`——运行产物（不入库，见 `.gitignore`）。

## 纪律注记

- GPU 段：部署→占用→测试→释放闭环（ht-smi Process 段复核）；排队等待不抢卡；
  nmi-breaker 伴跑 + fired 守卫；禁 pkill -f；复跑 ≥2 达标；
- CPU 密集段限核降优先级（taskset + nice）；
- 证据等级纪律：未实测不写成已证——② 段结论以 e2e PASS ×2 为限，不外推。
