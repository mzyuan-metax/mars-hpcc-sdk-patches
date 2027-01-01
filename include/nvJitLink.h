/* nvJitLink.h — Mars HTHPCC 统一声明面（桩头升级形态，与 libnvJitLink.so shim 配套）
 *
 * 单一事实源：本文件（patches/mars-compat-headers/nvJitLink.h）；
 * 安装态镜像：include/nvJitLink.h（仓惯例双份同源，改动须同步）；
 * shim 构建消费：patches/nvjitlink-shim/src/nvJitLink_shim.h（转发头）→ 本文件。
 *
 * 形态升级（生产化，GAPS #24 ②段补丁族 nvjitlink-shim）：
 *   旧桩 = inline 定义 + driver CUjit_input 枚举布局（PTX=0/PTX_V1=1/CUBIN=2/…）——
 *   无需库即可编译，但任何真实 JIT 链接调用运行期返回 NVJITLINK_ERROR_LIBRARY，
 *   且枚举值序与官方不符（混用 shim 库会枚举错位）。
 *   新桩 = **纯声明面 + 官方 nvJitLinkInputType 枚举**（NONE=0/CUBIN=1/PTX=2/
 *   LTOIR=3/FATBIN=4/OBJECT=5/LIBRARY=6/INDEX=7/ANY=8）+ 官方 nvJitLinkResult
 *   负码——与 shim 库声明面逐符号一致（官方 CUDA 12.x nvJitLink API 面，
 *   docs.nvidia.com/cuda/nvjitlink 核定）。
 *
 * 消费方口径（inline 语义移除的影响面，重要）：
 *   - 原 inline 桩消费方：编译过即可（无库依赖），运行期显式 ERROR_LIBRARY；
 *   - 新声明面消费方：**必须链接 shim 库**（-lnvJitLink，shim 在 LD_LIBRARY_PATH /
 *     rpath 可达；安装态 /opt/hpcc-patches/lib，env.sh/profile.d 已注入路径）——
 *     未链接时编译过、链接期 undefined symbol（显式失败，无静默假成功）；
 *   - decltype(&::nvJitLinkX) 类符号检查（librtcx 模式）：声明面满足——
 *     librtcx FOR_EACH_NVJITLINK_FUNC 14 函数全官方符号，零非官方引用
 *     （真机核验 26.12 代际树；JIT 默认禁用 LIBCUDF_JIT_ENABLED=false 不受影响，
 *     详见 patches/nvjitlink-shim/README.md「桩头统一」节）；
 *   - JIT 禁用类消费方（只声明不调用/不调用即不链接路径）：编译级无影响。
 *
 * 非官方扩展处置：
 *   - nvJitLinkGetInfo（旧桩特有、官方面无、librtcx decltype 历史需求）：
 *     **本头不提供、shim 不实现**——现行 librtcx 树零引用（真机 grep 核验），
 *     声明面与 shim 面保持逐符号一致（官方面契约）；需要该符号的假想消费方
 *     无现实对应物，不提供。
 *   - 旧桩非官方枚举项（NVJITLINK_INPUT_PTX_V1/OPTIXIR）：移除（librtcx 零引用，
 *     真机 grep 核验；官方面无此项）。
 *
 * 平台映射与门控（shim 侧实现，见 patches/nvjitlink-shim/src/nvjitlink_shim.c）：
 *   LTOIR 输入 → NVJITLINK_ERROR_LTO_NOT_ENABLED（DE-001 门控）；
 *   GetLinkedPtx/GetLinkedLTOIR 系列 → NVJITLINK_ERROR_NOT_FOUND；
 *   NONE/INDEX/ANY 输入 → NVJITLINK_ERROR_INVALID_INPUT。
 */
#ifndef MARS_NVJITLINK_H
#define MARS_NVJITLINK_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/* ---- 官方枚举（CUDA 12.x 值序，docs.nvidia.com/cuda/nvjitlink 核定） ---- */

typedef enum nvJitLinkResult {
  NVJITLINK_SUCCESS = 0,
  NVJITLINK_ERROR_HARDWARE = -1,
  NVJITLINK_ERROR_LIBRARY = -2,
  NVJITLINK_ERROR_VARIABLE = -3,
  NVJITLINK_ERROR_PARAMETER = -4,
  NVJITLINK_ERROR_NOT_FOUND = -5,
  NVJITLINK_ERROR_DRIVER = -6,
  NVJITLINK_UNKNOWN_ERROR = -7,
  NVJITLINK_ERROR_ARCH_MISMATCH = -8,
  NVJITLINK_ERROR_FINALIZE = -9,
  NVJITLINK_ERROR_INCOMPATIBLE_OPTIONS = -10,
  NVJITLINK_ERROR_INCORRECT_INPUT_TYPE = -11,
  NVJITLINK_ERROR_INTERNAL = -12,
  NVJITLINK_ERROR_INVALID_INPUT = -13,
  NVJITLINK_ERROR_LTO_NOT_ENABLED = -14,
  NVJITLINK_ERROR_MISSING_ARCH = -15,
  NVJITLINK_ERROR_MISSING_FATBIN = -16,
  NVJITLINK_ERROR_NULL_INPUT = -17,
  NVJITLINK_ERROR_NVVM_COMPILE = -18,
  NVJITLINK_ERROR_OUTDATED_LIBRARY = -19,
  NVJITLINK_ERROR_PTX_COMPILE = -20,
  NVJITLINK_ERROR_THREADPOOL = -21,
  NVJITLINK_ERROR_UNRECOGNIZED_ARCH = -22,
  NVJITLINK_ERROR_UNRECOGNIZED_INPUT = -23,
  NVJITLINK_ERROR_UNRECOGNIZED_OPTION = -24,
  NVJITLINK_ERROR_UNSUPPORTED_ARCH = -25
} nvJitLinkResult;

typedef enum nvJitLinkInputType {
  NVJITLINK_INPUT_NONE = 0,
  NVJITLINK_INPUT_CUBIN = 1,
  NVJITLINK_INPUT_PTX = 2,
  NVJITLINK_INPUT_LTOIR = 3,
  NVJITLINK_INPUT_FATBIN = 4,
  NVJITLINK_INPUT_OBJECT = 5,
  NVJITLINK_INPUT_LIBRARY = 6,
  NVJITLINK_INPUT_INDEX = 7,
  NVJITLINK_INPUT_ANY = 8
} nvJitLinkInputType;

typedef enum nvJitLinkOptions {
  NVJITLINK_OPTION_NONE = 0,
  NVJITLINK_OPTION_PRINT_CODE = 1,
  NVJITLINK_OPTION_PRINT_REGISTERS = 2,
  NVJITLINK_OPTION_TIME = 4
} nvJitLinkOptions;

typedef struct nvJitLink *nvJitLinkHandle;

/* ---- 官方函数面（声明；实现于 libnvJitLink.so——shim 或平台未来原生发行面） ---- */

nvJitLinkResult nvJitLinkCreate(nvJitLinkHandle *handle, unsigned int numOptions,
                                const char *const *options);
nvJitLinkResult nvJitLinkDestroy(nvJitLinkHandle *handle);
nvJitLinkResult nvJitLinkAddData(nvJitLinkHandle handle,
                                 nvJitLinkInputType inputType, const void *data,
                                 size_t size, const char *name);
nvJitLinkResult nvJitLinkAddFile(nvJitLinkHandle handle,
                                 nvJitLinkInputType inputType,
                                 const char *fileName);
nvJitLinkResult nvJitLinkComplete(nvJitLinkHandle handle);
nvJitLinkResult nvJitLinkGetErrorLog(nvJitLinkHandle handle, char *log);
nvJitLinkResult nvJitLinkGetErrorLogSize(nvJitLinkHandle handle, size_t *size);
nvJitLinkResult nvJitLinkGetInfoLog(nvJitLinkHandle handle, char *log);
nvJitLinkResult nvJitLinkGetInfoLogSize(nvJitLinkHandle handle, size_t *size);
nvJitLinkResult nvJitLinkGetLinkedCubin(nvJitLinkHandle handle, void *cubin);
nvJitLinkResult nvJitLinkGetLinkedCubinSize(nvJitLinkHandle handle,
                                            size_t *size);
nvJitLinkResult nvJitLinkGetLinkedPtx(nvJitLinkHandle handle, char *ptx);
nvJitLinkResult nvJitLinkGetLinkedPtxSize(nvJitLinkHandle handle, size_t *size);
nvJitLinkResult nvJitLinkGetLinkedLTOIR(nvJitLinkHandle handle, void *ltoir);
nvJitLinkResult nvJitLinkGetLinkedLTOIRSize(nvJitLinkHandle handle,
                                            size_t *size);
nvJitLinkResult nvJitLinkVersion(unsigned int *major, unsigned int *minor);
const char *nvJitLinkGetErrorString(nvJitLinkResult error);

#ifdef __cplusplus
}
#endif

#endif /* MARS_NVJITLINK_H */