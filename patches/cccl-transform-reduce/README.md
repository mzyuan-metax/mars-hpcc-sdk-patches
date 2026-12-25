# cuco 手术包（cugraph Route A 里程碑 1）——项目级 cuCollections 源码手术

**对象**：NVIDIA/cuCollections @ `9f69f1f17c1c`（rapids-cmake 26.12 versions.json 钉定；
SHA256=16e01575…3d85d 核验一致；cuco CMake 版本占位 0.0.1，身份以 commit pin 为准）。
**目标栈**：Mars HTHPCC（htcore1000，SDK 3.10.2.6，cu-bridge nvcc→cucc→htcc 链，
fa-cudir 工具链：CUDA 11.6 口径 + CCCL 2.8.2 代际树 + cccl/ 3.x 内容树 + hcCUB vendor 编码 101700）。
**性质**：头文件库手术（cuco 本体 0 PTX/0 编译单元）；全部改动可逐行审计、可一键回退
（手术树 = cuco-src 副本 + patch，原件不动）。

---

## 1. 缺口全景（为什么需要手术）

cuco 26.12 钉版目标栈 = CCCL≥3.6 + CUDA≥12 + 新代 CUB（含 TransformReduce）；
fa-cudir 实配代际全面落后。spike 阶段（GRAPH_SPIKE_REPORT.md §2.2）逐项定界 11 项缺口：
9 项小适配通过（门旁路/桩/转发/vendoring/门控回退），第 10 项 = hcCUB API 代际缺口
（`cub::DeviceReduce::TransformReduce` 供应商无），第 11 项 = `cuda::hash` 全 SDK 缺失。
本手术包 = 9 项既有适配的正式化 + 第 10/11 项闭环。

## 2. Patch 清单（对 cuco-src 的改动，共 2 文件）

### P1 `include/cuco/detail/__config`（全量替换；源文件 `patches/cuco-detail___config`）
逐行对照上游、带 `GRAPH-SPIKE-*`/`SPIKE-BYPASS-*` 标注，改动点：
| # | 改动 | 依据 |
|---|---|---|
| B1 | NVCC≥12 硬门旁路（保留 `__CUDACC_VER_*` 存在性检查与 extended-lambda 检查） | cu-bridge 报 11.6/CUDART 11060 |
| B2 | CCCL≥3.6 硬门移除 | cccl 树 CCCL_VERSION=2008002（内容代际新于版本头） |
| B3 | `__CUDA_ARCH_LIST__` 未定义 → 最小 arch 替身 700 | cu-bridge -gencode→`__CUDA_ARCH__=800`（htcore1000 映射口径；700 为 cuco 特性门最低档） |
| B4 | `CUCO_HAS_CUDA_BARRIER` 门控注释关闭 | cccl 树 cuda/barrier = 内联 PTX mbarrier（'=l' 64 位约束）= htcc 指令级硬墙（asm 仅 32 位整型寄存器；cu-bridge 无 PTX 指令级翻译）。关闭后 cuco 走**自带 #else 可移植回退**（strided copy + g.sync()，上游认可路径，非桩替 PTX） |
| B5 | 显式 `#include <cuda/graph_spike_ext>` | cuda::mul_hi / cuda::static_for 经传递 include 提供（fa-cudir 两树均无） |

### P2 `include/cuco/detail/open_addressing/open_addressing_impl.cuh`（unified diff；`patches/0002-*.patch`）
**TransformReduce 手术**（唯一改动点：`size(cuda::stream_ref)` 成员函数，2 调用点 :914/:926）：

- **依赖深度评估结论：仅诊断 API**。TransformReduce 在 cuco 全树仅出现于此 `size()`
  （"数满槽"：对 [0, capacity) 每个槽位跑 `is_filled(get_slot(i))` 再 plus 归约，init=0）。
  无其他消费者 → 手术影响面封闭。
- **处置：等价实现（非门控排除）**——保留 `size()` 公开 API 行为：
  ```
  嵌套 transform iterator（counting_iterator → get_slot → is_filled）
  + cub::DeviceReduce::Reduce（供应商在位 API）
  ```
  语义与上游逐参数等价：`sum_{i∈[0,capacity)} is_filled(get_slot(i))`，init `size_type{0}`。
  迭代器形态与同文件 `retrieve_all()` 的 `DeviceSelect::If` 输入同构（该供应商路径在位，
  先例已证——spike 编译阶段 DeviceSelect::If 调用无错误）。
- **为什么不能 include 层 shim**：`cub::DeviceReduce::TransformReduce` 是限定名 →
  模板 **phase-1（定义期）名称查找**强制其存在（即使宿主从未调用 `size()`，解析
  open_addressing_impl.cuh 即报错）→ 供应商库 API 面不可达，只能源手术或等 hcCUB 升级。
- **已知限制（记录在案）**：hcCUB `Reduce` 的 `num_items` 形参为 `int`（OffsetT=int 口径）
  → `static_cast<int>(capacity())` 在 capacity>2^31 时截断。里程碑 e2e 规模（≤2M 槽）
  远小于此；生产若需 >2^31 槽位 `size()`，需 hcCUB 升级或手写 count kernel 替换。
  上游 CUB TransformReduce 的 `std::size_t num_items` 口径差异 = 供应商 API 代际差异的
  一部分，非手术引入的语义偏差（截断仅影响超大容器的诊断计数）。

## 3. Overlay include 清单（vendored/转发适配件，10 文件）

构建 include 栈顺序（= 优先级，`build_e2e.sh` 固化；**铁律：fa-cudir 旧树后端目录
`detail/libcxx/include` 禁上 -I**——会遮蔽 htcc 内建 wrapper 的 `<stdlib.h>`，设备编译炸）：

```
1. overlay-hash/     cuda/functional            ← cuda::hash shim（murmurhash3_32；必须最先，
                                                    顶替 cccl cuda/functional[无 hash]；
                                                    自行转发 cccl proclaim_return_type 真头）
2. $CUDA_HOME/include/cccl                      ← cuda/std 真头（tuple/optional/__algorithm/
                                                    stream_ref/… 3.x 内容代际）
3. overlay-include/  cuda/stream                ← 转发 <cuda/stream_ref>（CCCL 3.x 更名）
                     cuda/utility               ← 转发 cuda/std/{utility,iterator}（3.x 代际头）
                     cuda/barrier               ← 名字占位桩（P1-B4 门控关后不被 include；
                                                    真实 block barrier 语义=__syncthreads 等价）
                     cuda/iterator              ← vendoring 四件套：counting/constant/transform
                                                    + make_*（get_slot 槽位引用语义保留）
                     cuda/graph_spike_ext       ← vendoring：cuda::mul_hi（uint32/uint64，
                                                    64 位=32-bit 分块 128 位乘积高位 emulation）
                                                    + cuda::static_for<N>（integral_constant<int32_t>
                                                    传参，匹配 bucket_probing_results 字段类型）
                     cuda/std/algorithm         ← 顶层 wrapper → cccl __algorithm 真头转发
                                                    （min/max/any_of/all_of/none_of；CCCL 3.x
                                                    移除顶层，cuco 5 文件 + cugraph 1 文件用）
                     cuda/std/__algorithm/{min,max}.h  ← 旧树 backup（cccl 真头在位时被遮蔽）
                     cuda/std/__cccl/ptx_isa.h ← 旧树 backup 桩（同上）
4. <手术树>/include                            ← cuco 源码（P1/P2 手术后）
5. /opt/hpcc/include                           ← hcCUB/thrust 等供应商头
```

## 4. cuda::hash shim（第 11 项闭环）

- **形态**：`cuda::hash<T, A>`（A=xxhash_32/murmurhash3_32 同实现顶替）+ `hash_algorithm`
  枚举 + `proclaim_return_type` 转发（cccl 真头）。T 覆盖 int32/uint32/int64/uint64。
- **murmurhash3_32 = canonical MurmurHash3_x86_32 单块特化**（4 字节输入、seed=0：
  body 单块 → `h^=4` → fmix32）——与 CCCL 对 32 位 key 的算法同构。
- **正确性口径**：int32/uint32 面与 canonical 算法**位一致**（tests/s4 对 host 独立转写的
  全长度参考实现逐位对拍 65536 key + 空输入向量自校验）；uint64 面=两半 XOR 近似
  （仅影响桶分布、不影响容器正确性）；xxhash_32 以 murmur 实现顶替（cuco 默认哈希路径
  仅要求分布质量，s4-④ 容器冒烟验证）。
- **生产建议**：正式移植应 vendor 真 CCCL 实现或推动厂商工具链补齐（shim 注释已声明）。

## 5. 构建与验证（真机口径）

```bash
# 真机，工作目录 <手术包所在目录>
./apply_surgery.sh ~/graph-spike/cuco-src ./cuco-surgery-tree   # 物化手术树
TREE=$PWD/cuco-surgery-tree ./build_e2e.sh all                  # 编译 s2/s3/s4/s5（限核）
./run_e2e.sh all                                                # GPU e2e（gpu-run.sh 排队）
ht-smi | tail -12                                               # 闭环复核：no process found
```

- 编译链：cu-bridge（`$CUDA_HOME/bin/nvcc`→cucc→htcc），`CUCC_TARGETS=htcore1000`，
  `-std=c++17 --expt-relaxed-constexpr --expt-extended-lambda`（cuco extended-lambda 硬要求）。
- 用例：s2=static_map e2e（spike 原案）；s3=static_set e2e（cugraph key_store 同款实例化）；
  s4=cuda::hash 端到端（位一致对拍+分布+默认哈希容器冒烟）；s5=容器级 warp64 行为
  （N=1M 规模、block∈{64,128,256} 不变性、重复并发去重、erase tombstone、size() 手术闭环）。
- 纪律：CPU 限核 `taskset -c 0-7 nice -n 10`；GPU 走 `~/gpu-run.sh -g 1 -t <秒>` 排队；
  测试毕 ht-smi 复核释放。

## 6. 回退与升级路径

- **回退**：手术树整体删除即回上游原样（cuco-src 原件零改动）。
- **自动解锁**：厂商工具链任一项升级（CCCL 3.x 完整化 / CUDA≥12 / 新代 hcCUB 含
  TransformReduce）→ 对应 patch 可逐项撤销（P1 各 bypass 独立、P2 单点）。
- **上游化建议**：P2 的"Reduce+嵌套 transform iterator"组合若被上游接受，可消除对
  TransformReduce 的硬依赖（cuco 侧 issue 候选）。

## 7. 证据索引

| # | 证据 | 位置 |
|---|---|---|
| S1 | hcCUB DeviceReduce 仅 Reduce/ReduceByKey（无 TransformReduce）；Reduce 签名（int num_items/hcError_t） | 真机 /opt/hpcc/include/cub/device/device_reduce.cuh:145 |
| S2 | TransformReduce 全树仅 2 调用点（size() 诊断） | cuco-src grep（open_addressing_impl.cuh:914/926） |
| S3 | cg_size=1 → device_ref 非 CG 路径无 warp 原语；CG 路径仅 cg_size>1 | probing_scheme.cuh:29 + open_addressing_ref_impl.cuh:368/427 |
| S4 | barrier include 受 CUCO_HAS_CUDA_BARRIER 门控（:27） | open_addressing_ref_impl.cuh:27-29 |
| S5 | cuco::pair tuple_size/tuple_element 特化在位（get_slot 结构化绑定前提） | detail/pair/tuple_helpers.inl:7-29 |
| E1-E12 | spike 阶段全量证据 | ../GRAPH_SPIKE_REPORT.md §6 |