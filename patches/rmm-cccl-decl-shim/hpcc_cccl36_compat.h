/*
 * Declaration-only compatibility shims for building RAPIDS-style C++ code that
 * includes CCCL 3.x <cuda/memory_resource> / <cuda/stream> headers.
 *
 * CCCL 3.x declares cuda::__driver wrappers referencing a few driver entry
 * points that the CUDA-compatibility bridge does not implement (kernel-object
 * API, library-managed globals, TMA descriptor encoding). RAPIDS code paths
 * never invoke these wrappers; the declarations exist solely to satisfy
 * CCCL compile-time symbol extraction (decltype(&::fn)). No definitions are
 * provided and no runtime behavior depends on them.
 *
 * This header is included from the shadow __cuda_runtime.h (platform/shadow-
 * include/shim2/) after the full bridge chain, so all cuda/hc name mappings
 * are already in effect. The shared bridge tree is never modified.
 */
#pragma once

/* The bridge maps CUgreenCtx/CUgreenCtx_st onto the same underlying types as
 * CUcontext (HCcontext/HCctx_st), colliding with CCCL forward-declaring its
 * own CUgreenCtx alias (struct CUgreenCtx_st; using CUgreenCtx =
 * CUgreenCtx_st*;) in <cuda/__device/logical_device*.h>. Remove the bridge
 * mappings so CCCL's own alias applies; green-context code paths are
 * version-gated out on this platform anyway. */
#ifdef CUgreenCtx_st
#undef CUgreenCtx_st
#endif
#ifdef CUgreenCtx
#undef CUgreenCtx
#endif

#if !defined(HPCC_CCCL36_COMPAT_SHIM_DEFINED)
#define HPCC_CCCL36_COMPAT_SHIM_DEFINED

/* TMA descriptor types: absent from the bridge (no TMA on this platform).
 * CUtensorMap uses the same complete-definition form as CCCL's own
 * forward-declaration in <cuda/barrier> (value struct typedef); the opaque
 * 128-byte layout matches the CUDA descriptor size. */
struct CUtensorMap_st {
  unsigned long long opaque[16];  // 128-byte opaque TMA descriptor (CUDA layout)
};
typedef struct CUtensorMap_st CUtensorMap;

enum CUtensorMapDataType_shim {
  CU_TENSOR_MAP_DATA_TYPE_UINT8 = 0,
  CU_TENSOR_MAP_DATA_TYPE_UINT16 = 1,
  CU_TENSOR_MAP_DATA_TYPE_UINT32 = 2,
  CU_TENSOR_MAP_DATA_TYPE_INT32 = 3,
  CU_TENSOR_MAP_DATA_TYPE_UINT64 = 4,
  CU_TENSOR_MAP_DATA_TYPE_INT64 = 5,
  CU_TENSOR_MAP_DATA_TYPE_FLOAT16 = 6,
  CU_TENSOR_MAP_DATA_TYPE_FLOAT32 = 7,
  CU_TENSOR_MAP_DATA_TYPE_FLOAT64 = 8,
  CU_TENSOR_MAP_DATA_TYPE_BFLOAT16 = 9,
  CU_TENSOR_MAP_DATA_TYPE_FLOAT32_FTZ = 10,
  CU_TENSOR_MAP_DATA_TYPE_TFLOAT32 = 11,
  CU_TENSOR_MAP_DATA_TYPE_TFLOAT32_FTZ = 12,
  CU_TENSOR_MAP_DATA_TYPE_16U4_ALIGN8B = 13,
  CU_TENSOR_MAP_DATA_TYPE_16U4_ALIGN16B = 14,
  CU_TENSOR_MAP_DATA_TYPE_16U6_ALIGN16B = 15,
};
typedef enum CUtensorMapDataType_shim CUtensorMapDataType;
typedef int CUtensorMapInterleave;
typedef int CUtensorMapSwizzle;
typedef int CUtensorMapL2promotion;
typedef int CUtensorMapFloatOOBfill;

#include <cstddef>

extern "C" {
CUresult cuKernelGetFunction(CUfunction* hFunc, CUkernel hKernel);
CUresult cuKernelGetAttribute(int* value, CUfunction_attribute attrib, CUkernel hKernel,
                              CUdevice hDevice);
CUresult cuLibraryGetGlobal(CUdeviceptr* dptr, size_t* bytes, CUlibrary library,
                            const char* name);
CUresult cuLibraryGetManaged(CUdeviceptr* dptr, size_t* bytes, CUlibrary library,
                             const char* name);
CUresult cuTensorMapEncodeTiled(CUtensorMap* tensorMap, CUtensorMapDataType tensorDataType,
                                cuuint32_t tensorRank, void* globalAddress,
                                const cuuint64_t* globalDim, const cuuint64_t* globalStrides,
                                const cuuint32_t* boxDim, const cuuint32_t* elementStrides,
                                CUtensorMapInterleave interleave, CUtensorMapSwizzle swizzle,
                                CUtensorMapL2promotion l2Promotion, CUtensorMapFloatOOBfill oobFill);
}

#endif  // HPCC_CCCL36_COMPAT_SHIM_DEFINED