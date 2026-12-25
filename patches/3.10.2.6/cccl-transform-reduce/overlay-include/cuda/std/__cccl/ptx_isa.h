// Spike 2 overlay 桩：cuco 26.12 钉版 include <cuda/std/__cccl/ptx_isa.h>（CCCL 3.x 布局），
// fa-cudir 旧树无此头。桩不定义 __cccl_ptx_isa → cuco 中相关 #if 分支按 0 处理（保守关闭，
// arch 替身 700 下本就不该激活 128-bit 原子路径）。
#ifndef __CCCL_PTX_ISA_H_GRAPH_SPIKE_STUB
#define __CCCL_PTX_ISA_H_GRAPH_SPIKE_STUB
#endif
