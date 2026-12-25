/* export_macro.h —— 模拟 namespace 导出宏模式（cudf CUDF_EXPORT 同族）
 *
 * 缺口背景（GAPS.md #8）：htcc 不传播 CXX/CUDA_VISIBILITY_PRESET hidden +
 * namespace 导出宏——g++ 把 hidden preset 下的导出宏传播为 DEFAULT，htcc 不
 * 传播 → 定义落成 HIDDEN，下游 cimport / 跨 TU 链接未定义。
 */
#pragma once

/* 导出宏：目标符号显式 default 可见性（覆盖 -fvisibility=hidden） */
#define PROBE_EXPORT __attribute__((visibility("default")))

namespace probe_ns {
PROBE_EXPORT int probe_exported_function(int x);
PROBE_EXPORT int probe_exported_helper(int x);
} /* namespace probe_ns */
