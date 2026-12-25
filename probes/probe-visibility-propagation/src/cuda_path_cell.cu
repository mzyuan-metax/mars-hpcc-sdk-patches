/* cuda_path_cell.cu —— #8 CUDA 编译路径 visibility 定界格
 *
 * P86 触发在 CUDA target（CMake CXX+CUDA 双 preset hidden）。host-only 格已证
 * htcc 正确传播；本格测 CUDA 编译路径（.cu 经 htcc）下导出符号可见性是否同。
 */
#define PROBE_EXPORT __attribute__((visibility("default")))

namespace probe_cuda_ns {
PROBE_EXPORT int cuda_path_exported(int x);   /* 导出函数声明 */
}

__global__ void probe_kernel(int *out) { *out = 42; }   /* 触发设备编译路径 */

namespace probe_cuda_ns {
PROBE_EXPORT int cuda_path_exported(int x) { return x + 1; }
}
