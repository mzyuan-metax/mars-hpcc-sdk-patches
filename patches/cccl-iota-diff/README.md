# cccl-iota-diff —— staged CCCL int128 墙补丁

## 目标缺口

GAPS.md #7——htcc 设备端 `__int128` 表达式墙（cuml W-C1）：CCCL
`cuda::__get_wider_signed<_Tp>` 在 `_CCCL_HAS_INT128()` 为真且 `sizeof(_Tp) >= 8` 时返回
`__int128_t` → `counting_iterator<unsigned long>::difference_type` = `__int128` →
`hc_cub::for_each` 的 `static_cast<size_type>(thrust::distance(...))` 表达式上下文被拒。

**定界备注（2026-12-25 探针）**：孤立 int128 表达式（host 全格 + 设备格）在 htcc 下编译
通过——真实触发依赖 CCCL/hc_cub 库头实例化链（见 `probes/probe-int128-expr-matrix/`）。
本补丁在差值类型推导源头回落，绕开触发链。

## 应用方法

```bash
python3 patch_cccl_iota_diff.py <staged-CCCL树>/cuda/__fwd/iterator.h
```

单行替换：`__get_wider_signed` 的 int128 分支回落 `long long`（与非 int128 平台分支同构——
counting iterator 差值类型 `long long` 语义充分；8 字节起点的差值不会超出 `long long` 范围）。
`MARS-PATCH-IOTA-DIFF` marker 幂等防重入。影响面仅 `__get_wider_signed`（counting_iterator
差值推导专用），`_CCCL_HAS_INT128` 全局语义不动。

## 验证记录

- **来源项目实证**：cuml-mars W-C1 墙（真机 pca.cu/tsvd.cu → raft svd.cuh → reverse.cuh →
  thrust::for_each 消费链）；补丁应用后 cuml 构建打通、双轨 55/55 PASS vs sklearn/scipy。
- 详见 cuml-mars 仓 `mars/docs/` 与 `mars-hpcc-cuml` 技能（W-C1 处置）。

## 来源

cuml-mars（W-C1 iota-diff 墙，2026-12-24 真机定界）。
