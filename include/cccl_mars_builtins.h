/* cccl_mars_builtins.h — Mars HTHPCC port: address-space builtin shims for vanilla CCCL 3.6.
 *
 * htcc device built-in probe (real machine, cu-bridge, 2026-12-23):
 *   __isGlobal  OK      __isShared  OK      __isLocal   OK
 *   __isConstant MISSING __isManaged MISSING __isDevice  MISSING
 *
 * Vanilla CCCL 3.6 cuda/__memory/address_space.h (NVCC>=12.3 branch) calls the missing
 * three. This header is force-included (-include) ahead of every TU so the CCCL bodies
 * parse/compile; semantics are conservative approximations (see AGENTS.md known limits):
 *   __isConstant(p) -> false   (no constant-space detection on this platform)
 *   __isManaged(p)  -> false   (managed memory exists but is not pointer-detectable)
 *   __isDevice(p)   -> __isGlobal(p)  (device-resident := global; constant excluded above)
 *
 * Reserved-identifier shims: double-underscore names, global scope — port-local practice,
 * not for upstream consumption.
 */
#ifndef CCCL_MARS_BUILTINS_H
#define CCCL_MARS_BUILTINS_H

#if defined(__CUDA_ARCH__)
/* device pass */
__device__ static inline bool __isConstant(const void*) { return false; }
__device__ static inline bool __isManaged(const void*) { return false; }
__device__ static inline bool __isDevice(const void* __p) { return __isGlobal(__p); }
#else
/* host pass: bodies of _CCCL_DEVICE_API functions are parsed by the host compiler;
 * provide inert declarations so name lookup succeeds. Never meaningfully called. */
static inline bool __isConstant(const void*) { return false; }
static inline bool __isManaged(const void*) { return false; }
static inline bool __isDevice(const void* __p) { (void)__p; return false; }
#endif

/* ---------------------------------------------------------------------------
 * TMA tensor-map driver types (CUDA 12.x cuda.h subset).
 *
 * Vanilla CCCL 3.6 cuda/__driver/driver_api.h references the TMA type family
 * unconditionally (__cutensormap_size_bytes & co.); the platform's CUDA 11.6
 * generation bridge headers predate TMA. Values mirror the public CUDA driver
 * enum; TMA encode paths are never invoked on this platform (cudf has no TMA
 * usage), so exact values are functionally irrelevant — they only need to
 * satisfy compilation.
 * ------------------------------------------------------------------------ */
#ifndef CCCL_MARS_TMA_SHIM_DEFINED
#define CCCL_MARS_TMA_SHIM_DEFINED

typedef enum CUtensorMapDataType_enum {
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
  CU_TENSOR_MAP_DATA_TYPE_16U4_ALIGN8B = 12,
  CU_TENSOR_MAP_DATA_TYPE_16U4_ALIGN16B = 13,
  CU_TENSOR_MAP_DATA_TYPE_16U6_ALIGN16B = 14,
  CU_TENSOR_MAP_DATA_TYPE_TFLOAT32_FTZ = 15
} CUtensorMapDataType;

typedef enum CUtensorMapInterleave_enum { CU_TENSOR_MAP_INTERLEAVE_NONE = 0 } CUtensorMapInterleave;
typedef enum CUtensorMapSwizzle_enum { CU_TENSOR_MAP_SWIZZLE_NONE = 0 } CUtensorMapSwizzle;
typedef enum CUtensorMapL2promotion_enum { CU_TENSOR_MAP_L2_PROMOTION_NONE = 0 } CUtensorMapL2promotion;
typedef enum CUtensorMapFloatOOBfill_enum { CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE = 0 } CUtensorMapFloatOOBfill;

struct CUtensorMap_s {
  unsigned char __internal[128];
};
typedef struct CUtensorMap_s CUtensorMap;

#endif /* CCCL_MARS_TMA_SHIM_DEFINED */

#endif /* CCCL_MARS_BUILTINS_H */
/* ---------------------------------------------------------------------------
 * CUDA 12.x kernel/library handle types (librtcx: algorithm_launcher.hpp uses
 * cudaKernel_t/cudaLibrary_t; the platform's 11.6-gen bridge lacks them).
 * Opaque pointer typedefs — compatible with any handle pointer at call sites.
 * Force-included globally; cudf itself never uses these names.
 * ------------------------------------------------------------------------ */
#ifndef CCCL_MARS_CUDA12_HANDLE_TYPES
#define CCCL_MARS_CUDA12_HANDLE_TYPES
typedef void* cudaKernel_t;
typedef void* cudaLibrary_t;
#endif

/* ---------------------------------------------------------------------------
 * librtcx calls the CUDA library-management API with "cuda" prefixes
 * (cudaLibraryUnload/LoadData/GetKernel); no CUDA version declares those
 * runtime names (library management is driver-only: cuLibrary*). The platform
 * bridge exposes the driver-prefix names -> map them. Macros expand at use
 * sites (after the bridge headers are included).
 * ------------------------------------------------------------------------ */
#ifndef CCCL_MARS_LIBRARY_API_MAP
#define CCCL_MARS_LIBRARY_API_MAP
#define cudaLibraryUnload    cuLibraryUnload
#define cudaLibraryLoadData  cuLibraryLoadData
#define cudaLibraryGetKernel cuLibraryGetKernel
#endif

/* ---------------------------------------------------------------------------
 * cudf type_dispatcher.hpp CUDF_TYPE_MAPPING (Mars HTHPCC port, P13):
 * the upstream specialization macro defines base_type_to_id<Type>() WITHOUT
 * execution-space attributes while the primary template (type_dispatcher.hpp:44)
 * is CUDF_HOST_DEVICE (__host__ __device__). nvcc tolerates the mismatch;
 * htcc/clang-cuda rejects it ("candidate template ignored: target attributes
 * do not match" -> "no function template matches function template
 * specialization 'base_type_to_id'"), breaking every .cu TU (types.hpp is
 * ubiquitous). Upstream guards the macro with #ifndef CUDF_TYPE_MAPPING and
 * this header is force-included (-include) ahead of every TU, so we pre-define
 * the fixed version here: identical body, CUDF_HOST_DEVICE added to the
 * base_type_to_id specialization. Zero cudf source change.
 * ------------------------------------------------------------------------ */
#ifndef CCCL_MARS_CUDF_TYPE_MAPPING
#define CCCL_MARS_CUDF_TYPE_MAPPING
#ifndef CUDF_TYPE_MAPPING
#define CUDF_TYPE_MAPPING(Type, Id)                        \
  template <>                                              \
  CUDF_HOST_DEVICE constexpr inline type_id base_type_to_id<Type>() \
  {                                                        \
    return Id;                                             \
  }                                                        \
  template <>                                              \
  inline std::string type_to_name_impl::operator()<Type>() \
  {                                                        \
    return CUDF_STRINGIFY(Type);                           \
  }                                                        \
  template <>                                              \
  struct id_to_type_impl<Id> {                             \
    using type = Type;                                     \
  };
#endif
#endif
