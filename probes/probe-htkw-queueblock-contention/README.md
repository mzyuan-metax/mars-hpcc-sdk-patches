# probe-htkw-queueblock-contention — htkwCreateQueueBlock type:21 争用定界探针

> 对应缺口：GAPS.md #25（htkw queue block 创建跨进程争用 → ioctl 超时重试 → 无超时等待）。
> 来源：vllm-mars issue #4（`vllm bench serve` 结果输出后进程不退出；
> 证据包 mars-hpcc-data `projects/vllm-mars/data/work-artifacts/issue4-bench-exit/`，commit 79f0e58）。
> 同签名跨框架记录：sglang bring-up、llama.cpp-mars 2026-12-26 backlog。

## 现象（移交定界）

- vllm bench 客户端结果完整输出后进程不退出；stderr 每 ~10.24s 刷
  `[HTKW][E]queues.c:844 [htkwCreateQueueBlock] ioctl create queue block timeout, gpu_id:45112 type:21. Retrying.`；
  重试若干次后转入**无超时等待**（主线程 wchan=`htos_wait_event_interruptible`），进程不可自行终止。
- 判别实验（移交方已做）：kill vllm serve 后挂起客户端 ~20s 内 rc=0 退出 → 争用对象 = 对端进程活动 GPU 上下文。
- 本探针目标：剥离 vllm/torch 依赖的最小复现 + 边界定界矩阵 + 行级/符号级取证。

## 静态取证（行级证据，SDK 3.10.2.6，sha256 在案）

环境基线：`libhtc-runtime64.so.1.3.0` sha256=`ef941e32...7348`、
`libhtkw.so.1.0.6` sha256=`5bbfdb84...d246`（本地与真机一致）。

### 1. type:21 语义 = `HT_QUEUE_COMPUTE_MQL`

公开 SDK 头 `/opt/hpcc/include/htkw/htkwtypes.h:724-751` `HT_QUEUE_TYPE` 枚举：

```
HT_QUEUE_COMPUTE     = 1   // PM4 compatible Compute Queue
HT_QUEUE_SDMA        = 2   // PCIe optimized SDMA Queue
...
HT_QUEUE_COMPUTE_MQL = 21  // HT MQL packet compatible Compute Queue   ← 本缺口
HT_QUEUE_DMA_MQL     = 22  // HT MQL packet compatible DMA Queue
HT_QUEUE_DMA_MQL_X   = 23
```

即：**type:21 = MQL 报文兼容计算队列**。运行时（非 htkw 直调方）经
`htkwCreateQueueBlock(NodeId, Type, QueuePercentage, Priority, QueueAddress,
QueueSizeInBytes, Event, queueWatchDogTime, QueueResource, pHwEngineId)` 创建
（声明见 `htkw/htkw.h:283`）。

### 2. 运行时调用点 = `htc::CEQueue::acquireQueue`（计算队列）/ DMAQueue（type 2）

`libhtc-runtime64.so.1.3.0` 反汇编（objdump）：

- `+0x4cc03`：`mov $0x15,%esi; call htkwCreateQueueBlock@plt` —— 位于
  `_ZN3htc7CEQueue12acquireQueueEb`（`htc::CEQueue::acquireQueue(bool)`）内，
  **type=0x15=21**；同函数另有一处 `HPCC_EXT_MPS_MODE` 分支的等价调用。
  失败路径（`test %eax,%eax; jne`）：`HPCC_DBG_LAUNCH_MODE` 在位 → 抛
  `HtcException(0x1008)`；否则静默继续（release 口径）。
- `+0x4e44c`：`mov $0x2,%esi` —— DMA 队列（type=2=SDMA）创建点。
- 运行时字符串佐证：`"CEQueue create failed at htkwCreateQueueBlock."` /
  `"DMAQueue create failed at htkwCreateQueueBlock."`（assert 文案）。

即：**活动上下文/计算路径的队列获取（CEQueue::acquireQueue）是 type:21 的唯一
运行时来源**；teardown 期出现的 type:21 重试 = 退出期仍有队列获取动作
（队列已销毁后的重建/排空路径），此时对端活动上下文占据 GPU 调度资源。

### 3. htkwCreateQueueBlock 重试机制（libhtkw.so.1.0.6 `+0x1deb0`，2957B）

反汇编要点（`/tmp` 工作副本 `createqblock.asm`，要点摘录）：

- ioctl 命令字 `0xC0B84B02`（`+0x1e1ce: mov $0xc0b84b02,%esi; call kmtIoctl`）
  = 内核驱动 queue block 创建 ioctl。
- `+0x1e1d8: cmp $0xffffffff` → ioctl 返回 -1；`+0x1e1e1: cmpl $0x6e,(%r14)`
  → **仅 errno==110(ETIMEDOUT) 进入重试路径**；其他 errno → 记日志后失败返回。
- 日志行号/格式串（.rodata 取证）：
  - `queues.c:844`（0x34c）`[Hint]ioctl create queue block timeout, gpu_id:%d type:%d. Retrying.`
    ← 现场刷屏行；
  - `queues.c:858`（0x35a）`[Hint]Retried ioctl create queue block succeed, gpu_id:%d type:%d.`
    ← 重试成功行（真机已捕获，见下）；
  - `queues.c:850`（0x352）`ioctl create queue block failed %d`（非超时错误）；
  - `queues.c:828`（0x33c）`ioctl create queue block timeout %d`（预算耗尽，ret=-1，
    随后 `htkwFreeQueueInfo` + 返回错误码 0x33=51）。
- 重试预算：`time()/difftime` 对拍预算寄存器（r13，来自入参/全局配置指针解引用
  `+0x1e13b`）；预算=0 时走计数路径（`0xe0(%rsp)` 计数器递减循环）。
  **现场行为（vllm 案 + 本探针）：争用持续时重试不止（≥15 次 / ≥12min），
  未见 828 行「预算耗尽失败返回」日志 → 争用场景下重试预算实际不生效或极大。**

### 4. 内核侧超时参数（只读取证，改参需 sudo——未动）

`/sys/module/mars/parameters/`（真机）：

- `gpu_sched_timeout = 10000`（ms）—— 与现场 ~10.24s 重试周期吻合
  （内核 ioctl 内等待 ~10s 超时返回 ETIMEDOUT + 用户态 ~0.24s 间隔）。
- `async_deq_timeout_count = 150`、`ce_deq_timeout_check = Y`、
  `mailbox_timeout_scale = 1`、`enable_remove_device_wait = Y` —— 相关旋钮备查。

### 5. 挂起态 wchan 语义（移交取证 + 本探针复测）

- 重试阶段：主线程 wchan=`htos_wait_event_interruptible_timeout`
  （内核 ioctl 内的**带超时**事件等待 = gpu_sched_timeout 窗）；
- 重试耗尽/争用持续后：wchan=`htos_wait_event_interruptible`（**无超时**等待）
  —— 移交方在 vllm 客户端观测到；本探针在 hctlassEx 最小复现中复测（见结果节）。
- 该等待在 mars 驱动内核（htos 层），用户态不可中断绕开（信号无法终止进程，
  与移交方「进程不可终止」记录一致）。

## 探针组成（最小复现，剥离 vllm/torch）

| 组件 | 角色 |
|---|---|
| `src/holder.c` | 进程 A：`hcSetDevice`+`hcCtxCreate`+`hcMalloc`+memcpy 持有活动上下文；`--busy` 循环 H2D/D2H 保持调度器活动；超时/信号自行退出 |
| `src/churn.c` | 进程 B：`--op ctx/stream/mem/memcpy/sync` 循环操作 + `--op exit/teardown/reset` 三种退出路径（exit=自然退出模拟 vllm 客户端；teardown/reset=显式销毁对照——「是否可复用于非退出路径」） |
| `src/handle_probe.c` | htkw 直连探索：dlopen `libhtkw.so.1` 直调 `htkwCreateQueueBlock(type=1/2/21/22)`，对照占用/空闲状态接口层响应形态 |
| `scripts/run_matrix.sh` | 边界矩阵编排（争用时机 × 操作类型 × 设备），逐格 rc/type21 计数/挂起判定入 `summary.tsv` |
| `scripts/collect_hang_evidence.sh` | 挂起现场取证（wchan/逐线程 wchan/fd/映射库/内核栈若可读） |
| `scripts/nmi-guard.sh` | 共享真机 NMI/硬件错误熔断伴跑（journalctl -k 口径，与生态 nmi-breaker 同关键字） |
| `scripts/run_torch_cell.sh` | torch 级升级格（C 探针不触发时的上下文依赖升级，fa-venv 等 mars torch） |

另：**已实证的最小复现载体** = 姊妹探针 `probes/probe-noh-device-segfault/` 的
`hctlassex_no_device`（20 行 C，`hctlassExHandleCreate` 入口）——在 GPU 被对端
进程占用时，其**退出期 teardown** 即复现 type:21 重试风暴（见下节），无需
holder 人为构造。

## 编译与运行（真机）

```bash
# 真机（test@<mars 真机>），host-only 编译，限核降优先级
bash scripts/build.sh                       # holder/churn/handle_probe → bin/
# 姊妹探针（hctlassEx 载体）
bash ../probe-noh-device-segfault/scripts/build.sh

# 全矩阵（dev0；NMI 伴跑内置；开跑前 ht-smi 复核目标卡空闲）
bash scripts/run_matrix.sh --device 0
# 快速五格
bash scripts/run_matrix.sh --device 0 --quick
# 单格
bash scripts/run_matrix.sh --device 0 --cells M06-exit-idleholder

# 挂起现场（另窗口）
bash scripts/collect_hang_evidence.sh <pid> <out.txt>
```

纪律：一卡一任务串行；结束按 PID kill holder + `ht-smi` 复核 no process found；
禁 pkill -f；改内核参数需 sudo（本探针只读 `/sys/module/mars/parameters/`）。

## 真机结果（2026-12-28，SDK 3.10.2.6，Mars GPU ×2 共享机）

### A. 最小复现（hctlassEx 载体，GPU 被对端 sglang 负载占用窗内）

`hctlassex_no_device`（设备可见态）：`hctlassExHandleCreate` 成功 → main 返回
「EXIT clean」打印后，**进程不退出**，teardown 期 stderr 刷 type:21：

```
[08:24:28.527][HTKW][E]queues.c:844 [htkwCreateQueueBlock][Hint]ioctl create queue block timeout, gpu_id:45112 type:21. Retrying.
... 每 10.240s 一条，共 15 条（08:24:28 → 08:26:51）...
```

- 挂起态取证：3 线程，主线程 wchan=`htos_wait_event_interruptible_timeout`
  （重试阶段），另线程 `htos_schedule_timeout`/`futex_wait_queue_me`；
  fd 持有 `/dev/htcd` + `/dev/dri/renderD128/129`；映射 libhtc-runtime64/libhtkw。
- **与 vllm issue #4 签名逐字段一致**（同 queues.c:844、同 gpu_id:45112、同
  type:21、同 ~10.24s 周期、同「main 完成后不退出」形态）——**剥离 vllm/torch
  后缺口仍复现 → 驱动/运行时层缺口确证，非框架代码缺陷**。
- 争用窗波动期对照（同二进制）：3 次重试后
  `queues.c:858 Retried ioctl create queue block succeed` → rc=0 干净退出
  —— 重试环**可收敛**（争用解除即成功），收敛失败时即挂起。
- 环境注记：首轮复现进程在 15 次重试后被外部 SIGKILL（journalctl -k 无
  OOM/内核记录，非本探针所杀——共享机会话清理行为，记录在案）；重试窗内
  wchan 迁移（timeout→interruptible 无超时）的完整捕获见矩阵 M14 格。

### B. 边界矩阵（2026-12-28 真机，汇总 `summary.tsv`，原始日志 `evidence/run-*/`）

**C 级 16 格全 CLEAN（零 type:21、零重试、零挂起）**：

| 格 | 争用对端 | 操作 | 结果 |
|---|---|---|---|
| M00 | 无 | exit（自然退出） | CLEAN 1s |
| M01-M05 | holder 静置 256MB | ctx/stream/mem/memcpy/sync 循环 | 全 CLEAN |
| M06 | holder 静置 | exit（vllm 客户端模拟） | CLEAN 1s |
| M07 | holder 忙碌（DMA 循环） | exit | CLEAN 1s |
| M08/M09 | holder 静置 | teardown/reset（显式销毁） | CLEAN 1s |
| M10 | holder 在另一张卡 | exit（跨卡对照） | CLEAN 1s |
| M14 | holder 静置 | hctlassEx 退出 | CLEAN 1s |
| M15 | 无 | hctlassEx 退出 | CLEAN 1s |
| M16 | 3×已建 holder | exit | CLEAN 1s |
| M17 | holder 静置 | hard（_exit 绕过 teardown） | CLEAN 1s |

**重量级对照 5 格全 CLEAN**（run-20261228-084618-dev0）：M18-M21 = holder
50GB 显存预留（静置/忙碌 DMA）× {exit, hard, hctlassEx}——**大显存预留与
DMA 活动均不阻塞队列块创建**。

**torch 级 2 格全 CLEAN**（torch-contention-20261228-084947）：M22 = torch
计算活动持有者（持续 matmul）+ C 客户端 exit；M23 = 同持有者 + torch 客户端
自然退出（最贴近 vllm 客户端足迹）——**计算活动亦不阻塞**。

**并发创建 8 进程全 CLEAN**（concurrent-20261228-085213）：N=8 同时
ctx+alloc+memcpy+exit——零 type:21。

**定界结论**：触发需要**完整推理服务器足迹**的对端（全量运行时状态 + 大显存
预留 + 多队列拓扑；sglang/vllm serve 画像）。全部最小/准最小对端画像不触发。
serve 启动窗旁证：首轮 run（run-20261228-083013-dev0，污染注记见 REPORT §四）
C holder 创建 vs vllm serve 启动 → type:21（对端 = 完整服务器启动期）。

### C. htkw 直调探索（handle_probe）

M11/M12/M13（占用/空闲 × type 1/2/21/22）：`htkwOpenHTCD` 成功、
`htkwQueryQueue`/`htkwCreateQueueBlock` **即时返回 5
（HTKW_STATUS_INVALID_NODE_UNIT）**、零耗时零日志——无运行时前置资源
（ring buffer 等）时接口层直接拒绝，**不进内核等待路径**。type:21 超时
只存在于运行时中介路径（CEQueue::acquireQueue 全资源上下文）。

## 移交方四问（逐条回答）

**完整定界报告（四问逐条 + 证据索引 + 排期建议）= 同目录 `REPORT.md`**。
摘要：① type:21=`HT_QUEUE_COMPUTE_MQL`，运行时唯一来源 `CEQueue::acquireQueue`
（行级取证在案）；② 机制层定界（ETIMEDOUT 重试环 + 无超时等待迁移），资源
语义/无超时等待位置 = 需厂商（死路诚实定界）；③ 缓解配方三条已验证 + 一门控
（`recipes/htkw-queueblock-teardown-contention.md`）；④ 本线无代码可修（③类），
厂商 P0 = 重试耗尽失败返回（进程可终止性）。

## 回归门禁口径

SDK 升级/驱动更新后复跑 `run_matrix.sh --quick`；判据：
- M12（无争用 htkw 直调/teardown 基线）保持 CLEAN；
- M14（争用 teardown）若不再出现 type:21 重试 → **缺口消失自动告警「转支持」**
  （flagtree diag_transpose_gap 先例），同步 GAPS.md 与平台技能台账。
