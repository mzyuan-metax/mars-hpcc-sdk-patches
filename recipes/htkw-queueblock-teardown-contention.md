# 配方：htkw queue block 争用（type:21）teardown 挂起的门控缓解

**缺口**（GAPS.md #25）：`htkwCreateQueueBlock`（ioctl 0xC0B84B02）type:21 =
`HT_QUEUE_COMPUTE_MQL`（`htkw/htkwtypes.h:742`）队列块创建在**对端进程活动 GPU
上下文在位**时超时：内核 `gpu_sched_timeout`(=10000ms) 窗耗尽返回 ETIMEDOUT →
用户态（libhtkw `queues.c:844`）每 ~10.24s 一条 `Retrying.` 重试 → 争用持续时
重试不收敛并转入**无超时等待**（wchan=`htos_wait_event_interruptible`），进程
不可自行终止。高发窗口 = 进程退出期（解释器退出/运行时析构的队列重建/排空路径）。
跨框架同签名：vllm（issue #4）/ sglang（bring-up）/ llama.cpp-mars（2026-12-26
backlog「主机驱动态劣化」）。

**定界**（探针 `probes/probe-htkw-queueblock-contention/`，2026-12-28 真机）：

- 20 行 C 探针（`hctlassExHandleCreate` 入口，剥离 vllm/torch）复现同签名
  （同 queues.c:844、同 gpu_id、同 ~10.24s 周期、同「main 完成后不退出」形态）；
- 重试环**可收敛**：争用解除即 `queues.c:858 Retried ioctl create queue block
  succeed` → 干净退出（实测捕获）；不收敛 = 挂起；
- 停对端 GPU 进程 → 挂起客户端 ~20s 内 rc=0（vllm 案判别实验 + 本探针同口径）；
- htkw 直调（无运行时前置资源）即时返回 `HTKW_STATUS_INVALID_NODE_UNIT`(5)，
  不进 ioctl——type:21 超时只存在于运行时中介路径（CEQueue::acquireQueue）。

**分类**：③（驱动/内核 + 厂商用户态库；无源码可修）。本配方为**消费侧门控缓解**，
不替代驱动修复。

## 门控缓解（按优先级）

1. **teardown 窗错峰（首选，零代码）**：同卡「长驻服务进程 + 短命客户端进程」
   组合中，客户端退出期与对端活动上下文存在争用窗。编排侧保证：客户端进程
   退出前对端无上下文创建/销毁突发（如 bench 客户端等待 server 静默窗再退出；
   或客户端退出 = server 停止的前置顺序编排）。**判据**：ht-smi 对端进程在位
   期间不触发本方进程退出。

2. **停对端 GPU 进程（判别 + 急救）**：挂起现场 kill 对端 GPU 进程 → 本方 ~20s
   内收敛退出。适用于：交互式排障、CI 卡死急救。**不适用于**生产自动恢复
   （杀对端是破坏性动作）。

3. **进程退出策略（客户端侧）**：纯 HTTP/无 GPU 计算结果的客户端进程
   （如 bench 客户端），结果输出后以硬退出（`_exit(0)` / `os._exit(0)`）绕过
   解释器/运行时 teardown 的队列重建路径。**vllm 线 e2e 已验证（2026-12-28，
   issue4-mit-verify.log：force_exit 补丁后 BENCH1_RC=0 / ELAPSED=22s（原
   300–360s 超时强杀口径）/ type:21 计数 = 0 / 无残留进程；--save-result
   变体 json 有效）**；C 级同原理对照 = 探针 M06（自然退出，争用下挂起）
   vs M17（硬退出，争用下应干净退出）。**注意**：硬退出跳过一切清理（含正常
   应释放的资源），仅适用于「结果已落盘/已输出、无持久化状态」的进程；框架侧
   接入须评估 atexit 语义依赖（日志 flush、指标上报等先于硬退出完成）。

4. **环境变量旋钮（未证实有效，禁默认启用）**：运行时存在
   `HPCC_STREAM_CREATE_TIMEOUT` / `HPCC_EXT_STREAM_CREATE_TIMEOUT` /
   `HPCC_EXT_MONITOR_HANG_TIMEOUT` 等旋钮（libhtc-runtime 符号取证），但
   **无证据表明其作用于 htkwCreateQueueBlock 重试环**（该环预算在 libhtkw 内，
   旋钮映射未定界）。探针矩阵不预设；厂商确认映射前不得写入各线默认环境。

## 需厂商项（驱动线 PR 关键问题清单，转 mars-torch 驱动线）

1. `queues.c:844 htkwCreateQueueBlock` type:21 队列块的资源语义（GPU 侧什么资源
   被对端上下文占据导致创建超时？）与创建时机（为何 teardown 期仍创建）；
2. 重试预算耗尽后的行为应为**失败返回**（现有 queues.c:828 失败路径存在但争用
   场景未观测到触发）而非转入无超时等待——**进程可终止性保障**；
3. `gpu_sched_timeout` 等内核参数与用户态重试环的映射关系（是否有官方 knob）；
4. 跨框架复现记录（vllm/sglang/llama.cpp 三独立来源）→ 非框架问题佐证。

## 附带缺陷门控（GAPS.md #26，同文件附节）

无可见设备时 `hctlassExHandleCreate` 段错误（应优雅失败）：消费侧在 import/调用
hctlassEx 前做**设备可见性预检**（枚举 API / `HPCC_VISIBLE_DEVICES` 语义 /
ht-smi 口径），无设备即优雅降级（禁用相关特性路径）。注意设备枚举**只认
`HPCC_VISIBLE_DEVICES`**（HC/CUDA/HIP_VISIBLE_DEVICES 不生效——真机变体矩阵
实证）；预检门控须用同一变量口径，否则门控形同虚设。

## 回退条件

厂商驱动修复（重试耗尽失败返回 / 争用根因消除）后：复跑
`probes/probe-htkw-queueblock-contention/scripts/run_matrix.sh --quick`——
M14（争用 teardown）不再出现 type:21 重试 → **缺口消失自动告警「转支持」**，
GAPS.md #25 状态流转 + 平台技能台账双写；门控缓解配方保留为排障参考。

**来源**：vllm-mars issue #4（证据包 mars-hpcc-data
`projects/vllm-mars/data/work-artifacts/issue4-bench-exit/` commit 79f0e58）；
探针与行级取证见 `probes/probe-htkw-queueblock-contention/`、
`probes/probe-noh-device-segfault/`；台账见根 GAPS.md #25/#26。
