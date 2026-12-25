/* constraint_cells.cu —— htcc 内联汇编约束面定界矩阵
 *
 * 缺口背景（GAPS.md #6）：htcc 内联汇编约束面仅 32 位整型、不支持 64 位 `l`
 * 寄存器约束。来源：apex group_norm/fast_layer_norm + flash-moba LDSM + autodock mov.b64。
 *
 * 每格独立 kernel（逐格编译定界：哪一约束触发拒绝）。
 */

/* [格 r32] 32 位整型 r 约束（基线，应 OK） */
__global__ void cell_r32(int *out) {
    int x = 42, y;
    asm("mov.s32 %0, %1;" : "=r"(y) : "r"(x));
    *out = y;
}

/* [格 l64] 64 位整型 l 约束（预期缺口：htcc 不支持） */
__global__ void cell_l64(long long *out) {
    long long x = 42, y;
    asm("mov.s64 %0, %1;" : "=l"(y) : "l"(x));
    *out = y;
}

/* [格 h32] h 约束（16 位/高位，待定界） */
__global__ void cell_h32(unsigned short *out) {
    unsigned short x = 7, y;
    asm("mov.u16 %0, %1;" : "=h"(y) : "h"(x));
    *out = y;
}

/* [格 f32] f 约束（浮点，待定界） */
__global__ void cell_f32(float *out) {
    float x = 1.5f, y;
    asm("mov.f32 %0, %1;" : "=f"(y) : "f"(x));
    *out = y;
}

/* [格 d64] d 约束（64 位浮点，待定界） */
__global__ void cell_d64(double *out) {
    double x = 1.5, y;
    asm("mov.f64 %0, %1;" : "=d"(y) : "d"(x));
    *out = y;
}

/* [格 ld64_ptr] l 约束用于指针（64 位地址，待定界） */
__global__ void cell_ld64_ptr(long long *out, const long long *in) {
    long long addr;
    asm("mov.u64 %0, %1;" : "=l"(addr) : "l"((unsigned long long)in));
    *out = addr;
}
