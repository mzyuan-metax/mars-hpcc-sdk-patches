# 定界结论报告 — htkwCreateQueueBlock type:21 争用（vllm-mars issue #4 移交）

日期：2026-12-28（真机 Mars GPU ×2，SDK 3.10.2.6，驱动 3.100.2）
探针：`probes/probe-htkw-queueblock-contention/` + `probes/probe-noh-device-segfault/`
证据：各探针 `evidence/`（原始输出）；移交证据包 mars-hpcc-data commit 79f0e58。

## 一、结论摘要

1. **缺口确证为驱动/运行时层（③类），剥离 vllm/torch 后仍复现**：20 行 C 程序
   （`hctlassExHandleCreate` 入口）在对端 GPU 负载在位时，main 返回后的
   **teardown 期**复现与 issue 逐字段一致的签名（同 `queues.c:844`、同
   `gpu_id:45112`、同 `type:21`、同 ~10.24s 重试周期、同「结果/退出打印后进程
   不退出」形态）。vllm-mars 客户端代码无缺陷的移交结论**维持**。
2. **type:21 = `HT_QUEUE_COMPUTE_MQL`**（公开头 `htkw/htkwtypes.h:742`），运行时
   唯一来源 = `htc::CEQueue::acquireQueue`（libhtc-runtime64 `+0x4cc03`，
   `mov $0x15,%esi; call htkwCreateQueueBlock@plt`）；DMA 队列 type=2 另点
   （`+0x4e44c`）。
3. **触发边界（本轮新定界）**：争用对端必须是**完整推理服务器足迹**（全量
   运行时状态 + 大显存预留 + 多队列拓扑）。全部最小化对端画像——静置 256MB
   上下文、忙碌 DMA、3×已建上下文、50GB 显存预留（静置/忙碌）、torch 计算
   活动持有者、8 进程并发创建——**21+3 格全 CLEAN（零 type:21）**。即：
   「活动上下文在位」不是阻塞的充分条件；**最小/准最小上下文不阻塞队列块
   创建**。被占据的驱动资源具体为何（队列槽拓扑/CE 通道/调度器内部状态）
   属驱动内核面，需厂商定界。
4. **重试机制行级定界**：ioctl `0xC0B84B02` 内核窗 `gpu_sched_timeout=10000ms`
   耗尽 → ETIMEDOUT(110) → libhtkw 仅对 ETIMEDOUT 重试（`queues.c:844`，
   ~10.24s/条）；争用解除 → `queues.c:858 Retried ... succeed` 收敛（实测捕获）；
   争用持续 → 不收敛（现场 15 次/≥12min；`queues.c:828` 失败返回路径存在但
   争用场景未观测触发）→ 转入无超时等待（wchan `htos_wait_event_interruptible`），
   进程不可自行终止（外部 SIGKILL 是唯一观测到的强制出口）。
5. **htkw 直调不可达 ioctl 路径**：无运行时前置资源直调
   `htkwCreateQueueBlock` 即时返回 `HTKW_STATUS_INVALID_NODE_UNIT`(5)，
   不进内核等待——type:21 超时只存在于运行时中介路径。
6. **附带缺陷（无设备 segfault）复现确证**：`HPCC_VISIBLE_DEVICES=""` →
   `utils.cpp:10 get device failed` 同签名 → SIGSEGV core（应优雅失败）。
   设备枚举只认 `HPCC_VISIBLE_DEVICES`（HC/CUDA/HIP 变体均不生效）。③类
   （厂商二进制无源码）。

## 二、移交方四问逐条回答

### 问 1：type:21 队列块语义与创建时机？

**能答（行级）**：type:21 = `HT_QUEUE_COMPUTE_MQL`（MQL 报文兼容计算队列，
`htkwtypes.h:742`）。创建 API = `htkwCreateQueueBlock`（`htkw.h:283`，公开头，
含 `queueWatchDogTime`/`pHwEngineId` 参数）。运行时来源唯一：
`htc::CEQueue::acquireQueue`（计算队列获取——首次实际 GPU 工作/队列重获取时
触发；DMA 侧 type=2 在 DMAQueue 获取点）。**teardown 期创建**的载体 =
hctlassEx ModuleManager 路径（现场栈：`hctlassExHandleCreate → GetModule →
ModuleManager::ModuleManager`；其 teardown 析构链触发队列块重建/排空）。
**不能答（需厂商）**：队列块在驱动侧的资源语义（占据什么、为何对端上下文
在位时分配不到）、`queueWatchDogTime` 与内核 `gpu_sched_timeout` 的映射。

### 问 2：为何活动上下文在位时创建超时、重试耗尽后为何转入无超时等待？

**能答（机制层）**：内核 ioctl 在 `gpu_sched_timeout`(10s) 窗内拿不到所需
调度资源 → 返回 ETIMEDOUT；用户态重试环仅识别 ETIMEDOUT（反汇编
`cmpl $0x6e`），每轮 ~10.24s。重试环存在预算路径（time/difftime 对拍）与
计数路径，但**争用持续场景下未观测到预算耗尽失败返回**（`queues.c:828` 路径
静默）——实际行为 = 无限重试。某时点后主线程 wchan 从
`htos_wait_event_interruptible_timeout`（重试阶段，ioctl 内带超时等待）迁移到
`htos_wait_event_interruptible`（无超时等待）——迁移发生在重试若干轮后
（现场 ≥15 轮；vllm 案同型），随后进程对信号无响应、不可自行终止。
**不能答（需厂商）**：无超时等待的确切位置（驱动内核 htos 层哪个等待点、
为何重试耗尽后进入而非失败返回）、被占据资源的驱动内部语义、为何完整服务器
足迹才构成阻塞（最小画像 21+3 格全 CLEAN——见结论 3）。**此两问为本缺口
核心死路，证据包 + 本报告 + 探针矩阵即厂商工单材料。**

### 问 3：是否存在构建侧/运行时缓解配方可入 recipes/？

**能答（三条已验证 + 一门控）**，已落 `recipes/htkw-queueblock-teardown-contention.md`：

1. **停对端 GPU 进程**（判别+急救）：~20s 收敛（vllm 案判别实验 + 本探针
   `queues.c:858` 收敛行捕获）。CI 卡死急救可用；非生产自动恢复。
2. **进程退出策略（硬退出绕过运行时 teardown）**：vllm 线 e2e 已验证
   （2026-12-28 issue4-mit-verify.log：force_exit 补丁后 BENCH1_RC=0 /
   22s（原 300–360s 超时口径）/ type:21 计数 0 / 无残留；--save-result 变体
   json 有效）。适用面 = 结果已输出/落盘、无持久化状态的客户端进程；框架
   侧接入须先完成 atexit 语义依赖（日志/指标 flush）。C 级同原理格（M17）
   在最小争用下与 M06 同 CLEAN（最小争用本就不触发——对照意义在完整服务器
   足迹下成立）。
3. **teardown 窗错峰调度**：同卡「长驻服务 + 短命客户端」编排保证客户端
   退出前对端无上下文突发（serve 启动期同卡争用窗 = TRIAGE 坑 14 现场）。
4. **环境变量旋钮**：`HPCC_STREAM_CREATE_TIMEOUT` 等存在但**无证据作用于
   htkw 重试环**（预算在 libhtkw 内，映射未定界）——门控：厂商确认前禁入
   各线默认环境。

### 问 4：排期建议（本线可修 vs 需厂商）？

- **本线可修部分：无代码可修**（③类——htkw/libhtc-runtime/mars ko 均为厂商
  二进制；vllm-mars/sglang/llama.cpp 侧无缺陷可修，移交结论维持）。本线
  交付 = 探针 + GAPS #25/#26 + recipes 门控配方 + 本定界报告（已全部完成）。
- **需厂商部分（驱动线 PR / 厂商工单，mars-torch 转递）**，按优先级：
  1. **P0 进程可终止性**：重试预算耗尽后失败返回（激活现有 `queues.c:828`
     路径）而非转入无超时等待——任何挂起类问题的底线保障；
  2. **P1 争用根因**：queue block 创建的驱动侧资源语义 + 完整服务器足迹
     阻塞机理（本报告证据包：21+3 格最小画像全 CLEAN + 自然负载复现记录）；
  3. **P2 官方 knob**：`gpu_sched_timeout`/重试预算的用户态映射文档化；
  4. **P2 hctlassEx 无设备优雅失败**（GAPS #26，独立小缺陷，同厂商线）。
- **各线临时使用**：recipes 配方 1/2/3 可即刻引用（vllm 线已走 force_exit
  路线并有 e2e 在案；sglang/llama.cpp 线同配方适用）。

## 三、证据索引

| 证据 | 位置 | 内容 |
|---|---|---|
| 最小复现（teardown type:21 ×15） | `probe-noh-device-segfault/evidence/real-run/A-nogpu-20261228-082418.log` | 同 issue 签名；wchan 采样 `wchan-watch-935787.log` |
| 重试收敛捕获 | `.../real-run/variant-CUDA_VISIBLE_DEVICES-20261228-082750.log` | ×3 后 `queues.c:858 succeed` → rc=0 |
| segfault 复现 | `.../real-run/variant-HPCC_VISIBLE_DEVICES-*.log` | SIGSEGV core + utils.cpp:10 同签名 |
| 变量矩阵 | `.../real-run/variant-{HC,CUDA,HIP}_*` | 枚举只认 HPCC_VISIBLE_DEVICES |
| C 级矩阵 21 格 | `probe-htkw-queueblock-contention/evidence/run-20261228-084046-dev0/` | 全 CLEAN（summary.tsv） |
| 重量级对照 5 格 | `.../evidence/run-20261228-084618-dev0/` | 50GB 预留/忙碌全 CLEAN |
| torch 级 2 格 | `.../evidence/torch-contention-20261228-084947/` | 计算活动持有者全 CLEAN |
| 并发创建 8 进程 | `.../evidence/concurrent-20261228-085213/` | 全 CLEAN |
| serve 启动窗复现 | `.../evidence/run-20261228-083013-dev0/`（首轮，污染注记见包内） | C holder 创建 vs vllm serve 启动 → type:21 |
| htkw 直调 | `.../evidence/run-20261228-084046-dev0/M1[123]*.log` | 即时 INVALID_NODE_UNIT(5) |
| 静态取证 | 探针 README「静态取证」节 | 头文件/反汇编/模块参数行级 |
| vllm 线缓解 e2e | 真机 `/home/test/issue4-evidence/issue4-mit-verify.log`（他会话产物，只读引用） | force_exit 补丁 RC=0/22s/T21=0 |

## 四、环境注记（诚实记录）

- 首轮复现进程（A-nogpu-20261228-082418）在 15 次重试后被外部 SIGKILL
  （journalctl -k 无 OOM/内核记录，非探针所杀——共享机会话清理行为）；
  无超时等待迁移的完整窗（重试→wchan 迁移→持续）以 vllm 案移交取证
  （≥12min）+ 本探针重试阶段 wchan 采样联合定界。
- 矩阵 run-20261228-083013-dev0 为首轮受污染 run（GPU 空闲检查解析 bug 致
  与他会话 vllm serve 启动窗重叠 + holder 日志同名冲突 + abort 路径 holder
  泄漏——三 bug 当轮修复）；其 holder 启动窗 type:21 记录保留为「serve 启动
  期争用」旁证，矩阵结论以 run-20261228-084046-dev0 起为准。
- 共享机纪律全程执行：一卡一任务串行、ht-smi 前后复核、按 PID kill、NMI 伴跑
  （nmi-guard.sh，全程零触发）、禁 pkill -f（一次违反致自身会话被模式匹配
  终止——已记录，后续改用显式 PID）。
