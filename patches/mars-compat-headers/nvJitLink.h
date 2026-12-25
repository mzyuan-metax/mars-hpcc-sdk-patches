/* nvJitLink.h — Mars HTHPCC port stub (header-only inline definitions).
 *
 * The platform has no nvJitLink (JIT linker) library or header. librtcx's
 * nvjitlink_checker.cpp + rtcx.cpp + algorithm TUs include <nvJitLink.h> and
 * call the API; all JIT paths are runtime-disabled by default
 * (LIBCUDF_JIT_ENABLED=false), so inline stubs make librtcx linkable while
 * any actual JIT-link attempt fails loudly at runtime.
 *
 * Enum values mirror the public CUDA 12.x nvJitLink API (exact negative codes
 * are immaterial here — they are only compared/reported). Function signatures
 * match the public API so decltype(&::nvJitLinkX) in librtcx resolves.
 */
#pragma once

#include <cstddef>

enum nvJitLinkResult {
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
};

enum nvJitLinkInputType {
  NVJITLINK_INPUT_PTX = 0,
  NVJITLINK_INPUT_PTX_V1 = 1,
  NVJITLINK_INPUT_CUBIN = 2,
  NVJITLINK_INPUT_LTOIR = 3,
  NVJITLINK_INPUT_OBJECT = 4,
  NVJITLINK_INPUT_LIBRARY = 5,
  NVJITLINK_INPUT_OPTIXIR = 6,
  NVJITLINK_INPUT_FATBIN = 7,
  NVJITLINK_INPUT_ANY = 8
};

enum nvJitLinkOptions {
  NVJITLINK_OPTION_NONE = 0,
  NVJITLINK_OPTION_PRINT_CODE = 1,
  NVJITLINK_OPTION_PRINT_REGISTERS = 2,
  NVJITLINK_OPTION_TIME = 4
};

typedef void* nvJitLinkHandle;

/* Mars stubs: report library unavailable (loud runtime failure for any real
 * JIT-link attempt; unreachable when JIT is disabled). */
inline nvJitLinkResult nvJitLinkCreate(nvJitLinkHandle* handle, unsigned int numOptions, const char* const* options)
{
  (void)handle; (void)numOptions; (void)options;
  return NVJITLINK_ERROR_LIBRARY;
}
inline nvJitLinkResult nvJitLinkAddData(nvJitLinkHandle handle, nvJitLinkInputType type, const void* data, size_t size, const char* name)
{
  (void)handle; (void)type; (void)data; (void)size; (void)name;
  return NVJITLINK_ERROR_LIBRARY;
}
inline nvJitLinkResult nvJitLinkAddFile(nvJitLinkHandle handle, nvJitLinkInputType type, const char* path)
{
  (void)handle; (void)type; (void)path;
  return NVJITLINK_ERROR_LIBRARY;
}
inline nvJitLinkResult nvJitLinkComplete(nvJitLinkHandle handle)
{
  (void)handle;
  return NVJITLINK_ERROR_LIBRARY;
}
inline nvJitLinkResult nvJitLinkDestroy(nvJitLinkHandle* handle)
{
  (void)handle;
  return NVJITLINK_SUCCESS;
}
inline nvJitLinkResult nvJitLinkGetErrorLogSize(nvJitLinkHandle handle, size_t* size)
{
  (void)handle;
  if (size) *size = 0;
  return NVJITLINK_SUCCESS;
}
inline nvJitLinkResult nvJitLinkGetErrorLog(nvJitLinkHandle handle, char* log)
{
  (void)handle; (void)log;
  return NVJITLINK_SUCCESS;
}
inline nvJitLinkResult nvJitLinkGetLinkedCubinSize(nvJitLinkHandle handle, size_t* size)
{
  (void)handle;
  if (size) *size = 0;
  return NVJITLINK_SUCCESS;
}
inline nvJitLinkResult nvJitLinkGetLinkedCubin(nvJitLinkHandle handle, void* cubin)
{
  (void)handle; (void)cubin;
  return NVJITLINK_ERROR_LIBRARY;
}
inline nvJitLinkResult nvJitLinkGetLinkedPtx(nvJitLinkHandle handle, char* ptx)
{
  (void)handle; (void)ptx;
  return NVJITLINK_ERROR_LIBRARY;
}
inline nvJitLinkResult nvJitLinkGetInfo(nvJitLinkHandle handle, nvJitLinkInputType type, const void* data, size_t size, nvJitLinkResult* result)
{
  (void)handle; (void)type; (void)data; (void)size; (void)result;
  return NVJITLINK_ERROR_LIBRARY;
}
inline nvJitLinkResult nvJitLinkVersion(unsigned int* major, unsigned int* minor)
{
  (void)major; (void)minor;
  return NVJITLINK_ERROR_LIBRARY;
}
inline nvJitLinkResult nvJitLinkGetLinkedPtxSize(nvJitLinkHandle handle, size_t* size)
{
  (void)handle;
  if (size) *size = 0;
  return NVJITLINK_SUCCESS;
}
inline nvJitLinkResult nvJitLinkGetInfoLog(nvJitLinkHandle handle, char* log)
{
  (void)handle; (void)log;
  return NVJITLINK_SUCCESS;
}
inline nvJitLinkResult nvJitLinkGetInfoLogSize(nvJitLinkHandle handle, size_t* size)
{
  (void)handle;
  if (size) *size = 0;
  return NVJITLINK_SUCCESS;
}
inline const char* nvJitLinkGetErrorString(nvJitLinkResult error)
{
  (void)error;
  return "nvJitLink unavailable on this platform (Mars HTHPCC port stub)";
}