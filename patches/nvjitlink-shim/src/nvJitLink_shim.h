/* nvJitLink.h — Mars HTHPCC libnvJitLink.so shim 公共头（探针 B 原型）
 *
 * 官方 CUDA 12.x nvJitLink API 面（docs.nvidia.com/cuda/nvjitlink 核定）：
 *   - 枚举值官方语义（nvJitLinkInputType: NONE=0/CUBIN=1/PTX=2/LTOIR=3/
 *     FATBIN=4/OBJECT=5/LIBRARY=6/INDEX=7/ANY=8）——不复用 mars-compat-headers
 *     桩的 driver CUjit_input 布局旧枚举；
 *   - 函数为 extern 声明（实现于 libnvJitLink.so），非 inline 桩；
 *   - 与桩声明面的冲突点（以官方语义为准，另行报告）：
 *     a) 桩枚举 nvJitLinkInputType 值序不同（桩 PTX=0/PTX_V1=1/CUBIN=2/…）；
 *     b) 桩为 inline 定义（无需库），本头为声明 + 库实现；
 *     c) 桩含官方不存在的 nvJitLinkGetInfo（librtcx decltype 需求）——本头
 *        不提供（官方面无此函数），librtcx 类消费方继续走桩头。
 *
 * 平台映射（直链 libhcruntime 原生面）：
 *   nvJitLinkCreate/AddData/AddFile/Complete/Destroy → hcLink*（hc_runtime.h）
 *   LTOIR 输入 / GetLinkedPtx / GetLinkedLTOIR → ③ 死路门控（错误码返回）
 */
#ifndef MARS_NVJITLINK_SHIM_H
#define MARS_NVJITLINK_SHIM_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/* ---- 官方枚举（CUDA 12.x 值序） ---- */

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

/* ---- 官方函数面（声明；实现于 libnvJitLink.so） ---- */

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

#endif /* MARS_NVJITLINK_SHIM_H */