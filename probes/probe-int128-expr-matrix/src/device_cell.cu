/* device_cell.cu —— 设备路径定界格：__global__ kernel 内 int128 运算
 *
 * W-C1 发生在 cuml .cu 设备编译链；host 格（1-5）全过 → 假设缺口在设备路径。
 * 本格用 htcc 设备编译（.cu）验证：device 前端是否拒 int128 表达式。
 */
#include <cstdint>

__global__ void probe_device_int128_arith(__int128 *out, __int128 a, __int128 b) {
    *out = a + b;                       /* 设备端 int128 运算 */
}

__global__ void probe_device_int128_cast(long *out, __int128 v) {
    *out = static_cast<long>(v);        /* 设备端 int128 → long 转换 */
}

int main() { return 0; }
