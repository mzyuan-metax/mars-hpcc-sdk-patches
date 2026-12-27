/* nvjitlink_shim.c — libnvJitLink.so 最小实现（探针 B 原型）
 *
 * 路线：直链 libhcruntime 原生面（hcLink 与 hcrtc 族，CN_V02 文档面）——推荐路线。
 * 映射：官方 nvJitLinkInputType → hcJitInputType（语义复核清单 1–2 核定后定稿；
 *       PTX→Bitcode 取桥先例 CU_JIT_INPUT_PTX→MC_JIT_INPUT_BITCODE）。
 * 门控（③ 死路配方）：LTOIR 输入 → NVJITLINK_ERROR_LTO_NOT_ENABLED；
 *       INDEX/ANY/NONE 输入 → NVJITLINK_ERROR_INVALID_INPUT（平台无对应类型）；
 *       GetLinkedPtx/GetLinkedLTOIR 系列 → NVJITLINK_ERROR_NOT_FOUND
 *       （平台链接器单一镜像输出口，无 PTX/LTOIR 输出面）。
 * 选项解析：-arch=sm_NN（格式校验 + TargetFromContext 平台映射，显式 arch 枚举
 *       平台未公开——语义复核清单 3 核定）；-lto → hcJitOptionLto；-verbose →
 *       hcJitOptionLogVerbose；-time 接受但平台无对应（忽略并记 info log）。
 * 日志：Create 时注入 Error/InfoLogBuffer（官方 GetErrorLog/GetInfoLog 语义）。
 * 版本：nvJitLinkVersion 以 hcrtcVersion 为源（平台 rtc 版本；NVIDIA CUDA 版本
 *       语义不适用——如实记录，不伪造）。
 */
#include "nvJitLink_shim.h"

#include <hcr/hc_runtime.h>
#include <hcr/hcrtc.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define SHIM_MAX_INPUTS 64
#define SHIM_LOG_CAP 8192

struct input_rec {
  hcJitInputType type;
  void *data;      /* AddData: 借用指针（官方语义：Complete 前有效） */
  size_t size;
  char name[128];
};

struct nvJitLink {
  hcLinkState_t state;
  int created;
  int completed;
  /* 选项解析结果 */
  int arch_sm;          /* -arch=sm_NN 的 NN（0=未指定） */
  int lto;
  int verbose;
  int time_flag;
  /* 日志捕获 */
  char errlog[SHIM_LOG_CAP];
  size_t errlog_len;
  char infolog[SHIM_LOG_CAP];
  size_t infolog_len;
  size_t errlog_cap;
  size_t infolog_cap;
  /* 输入记录 */
  struct input_rec inputs[SHIM_MAX_INPUTS];
  int ninputs;
  /* 链接输出缓存（hcLinkComplete 返回的镜像指针，平台所有） */
  void *linked;
  size_t linked_size;
  /* hc 选项数组（Create 时构建） */
  hcJitOption hcopts[8];
  void *hcvals[8];
  int hnOpts;
};

static nvJitLinkResult map_hc(hcError_t e) {
  return (e == hcSuccess) ? NVJITLINK_SUCCESS : NVJITLINK_ERROR_INTERNAL;
}

nvJitLinkResult nvJitLinkCreate(nvJitLinkHandle *handle, unsigned int numOptions,
                                const char *const *options) {
  if (!handle) return NVJITLINK_ERROR_NULL_INPUT;
  *handle = NULL;
  struct nvJitLink *h = calloc(1, sizeof(*h));
  if (!h) return NVJITLINK_ERROR_LIBRARY;

  /* 选项解析（官方选项面子集：-arch/-lto/-verbose/-time/-O<N> 接受忽略） */
  for (unsigned i = 0; i < numOptions; i++) {
    const char *o = options[i];
    if (!o) continue;
    if (strncmp(o, "-arch=", 6) == 0) {
      const char *v = o + 6;
      if (strncmp(v, "sm_", 3) == 0) v += 3;
      int nn = atoi(v);
      if (nn <= 0) { free(h); return NVJITLINK_ERROR_UNRECOGNIZED_ARCH; }
      h->arch_sm = nn;
    } else if (strcmp(o, "-lto") == 0) {
      h->lto = 1;
    } else if (strcmp(o, "-verbose") == 0) {
      h->verbose = 1;
    } else if (strcmp(o, "-time") == 0) {
      h->time_flag = 1;
    } else if (strncmp(o, "-O", 2) == 0) {
      /* -O<N>：接受（平台 hcJitOptionOptimizationLevel 存在，暂不透传） */
    } else {
      free(h);
      return NVJITLINK_ERROR_UNRECOGNIZED_OPTION;
    }
  }

  /* 构建 hc 选项：日志缓冲必注入；-lto/-verbose 透传；
   * arch 映射：平台无公开显式 target 枚举 → TargetFromContext（清单 3 核定） */
  h->errlog_cap = SHIM_LOG_CAP;
  h->infolog_cap = SHIM_LOG_CAP;
  h->hcopts[h->hnOpts] = hcJitOptionErrorLogBuffer;
  h->hcvals[h->hnOpts++] = h->errlog;
  h->hcopts[h->hnOpts] = hcJitOptionErrorLogBufferSizeBytes;
  h->hcvals[h->hnOpts++] = &h->errlog_cap;
  h->hcopts[h->hnOpts] = hcJitOptionInfoLogBuffer;
  h->hcvals[h->hnOpts++] = h->infolog;
  h->hcopts[h->hnOpts] = hcJitOptionInfoLogBufferSizeBytes;
  h->hcvals[h->hnOpts++] = &h->infolog_cap;
  if (h->lto) {
    static int lto_val = 1;
    h->hcopts[h->hnOpts] = hcJitOptionLto;
    h->hcvals[h->hnOpts++] = &lto_val;
  }
  if (h->verbose) {
    static int verb_val = 1;
    h->hcopts[h->hnOpts] = hcJitOptionLogVerbose;
    h->hcvals[h->hnOpts++] = &verb_val;
  }
  {
    static int tfc_val = 1;
    h->hcopts[h->hnOpts] = hcJitOptionTargetFromContext;
    h->hcvals[h->hnOpts++] = &tfc_val;
  }

  hcError_t r = hcLinkCreate(h->hnOpts, h->hcopts, h->hcvals, &h->state);
  if (r != hcSuccess) {
    free(h);
    return map_hc(r);
  }
  h->created = 1;
  *handle = h;
  return NVJITLINK_SUCCESS;
}

static nvJitLinkResult map_input_type(nvJitLinkInputType t, hcJitInputType *out) {
  switch (t) {
    case NVJITLINK_INPUT_CUBIN:   *out = hcJitInputDeviceObject; return NVJITLINK_SUCCESS;
    case NVJITLINK_INPUT_PTX:     *out = hcJitInputBitcode;      return NVJITLINK_SUCCESS;
    case NVJITLINK_INPUT_FATBIN:  *out = hcJitInputFatbinary;    return NVJITLINK_SUCCESS;
    case NVJITLINK_INPUT_OBJECT:  *out = hcJitInputObject;       return NVJITLINK_SUCCESS;
    case NVJITLINK_INPUT_LIBRARY: *out = hcJitInputLibrary;      return NVJITLINK_SUCCESS;
    case NVJITLINK_INPUT_LTOIR:   return NVJITLINK_ERROR_LTO_NOT_ENABLED; /* ③ 门控 */
    default:                      return NVJITLINK_ERROR_INVALID_INPUT;   /* INDEX/ANY/NONE */
  }
}

nvJitLinkResult nvJitLinkAddData(nvJitLinkHandle handle,
                                 nvJitLinkInputType inputType, const void *data,
                                 size_t size, const char *name) {
  if (!handle || !handle->created) return NVJITLINK_ERROR_LIBRARY;
  if (!data && size > 0) return NVJITLINK_ERROR_NULL_INPUT;
  hcJitInputType ht;
  nvJitLinkResult mr = map_input_type(inputType, &ht);
  if (mr != NVJITLINK_SUCCESS) return mr;
  if (handle->ninputs >= SHIM_MAX_INPUTS) return NVJITLINK_ERROR_LIBRARY;
  hcError_t r = hcLinkAddData(handle->state, ht, (void *)data, size,
                              name ? name : "shim_input", 0, NULL, NULL);
  if (r != hcSuccess) return map_hc(r);
  struct input_rec *rec = &handle->inputs[handle->ninputs++];
  rec->type = ht;
  rec->data = (void *)data;
  rec->size = size;
  snprintf(rec->name, sizeof(rec->name), "%s", name ? name : "shim_input");
  return NVJITLINK_SUCCESS;
}

nvJitLinkResult nvJitLinkAddFile(nvJitLinkHandle handle,
                                 nvJitLinkInputType inputType,
                                 const char *fileName) {
  if (!handle || !handle->created) return NVJITLINK_ERROR_LIBRARY;
  if (!fileName) return NVJITLINK_ERROR_NULL_INPUT;
  hcJitInputType ht;
  nvJitLinkResult mr = map_input_type(inputType, &ht);
  if (mr != NVJITLINK_SUCCESS) return mr;
  hcError_t r = hcLinkAddFile(handle->state, ht, fileName, 0, NULL, NULL);
  return map_hc(r);
}

nvJitLinkResult nvJitLinkComplete(nvJitLinkHandle handle) {
  if (!handle || !handle->created) return NVJITLINK_ERROR_LIBRARY;
  if (handle->completed) return NVJITLINK_SUCCESS; /* 幂等 */
  hcError_t r = hcLinkComplete(handle->state, &handle->linked,
                               &handle->linked_size);
  if (r != hcSuccess) return map_hc(r);
  handle->completed = 1;
  return NVJITLINK_SUCCESS;
}

nvJitLinkResult nvJitLinkDestroy(nvJitLinkHandle *handle) {
  if (!handle || !*handle) return NVJITLINK_ERROR_NULL_INPUT;
  struct nvJitLink *h = *handle;
  if (h->created && h->state) hcLinkDestroy(h->state);
  free(h);
  *handle = NULL;
  return NVJITLINK_SUCCESS;
}

nvJitLinkResult nvJitLinkGetErrorLogSize(nvJitLinkHandle handle, size_t *size) {
  if (!handle || !handle->created || !size) return NVJITLINK_ERROR_LIBRARY;
  *size = strnlen(handle->errlog, SHIM_LOG_CAP - 1);
  return NVJITLINK_SUCCESS;
}

nvJitLinkResult nvJitLinkGetErrorLog(nvJitLinkHandle handle, char *log) {
  if (!handle || !handle->created || !log) return NVJITLINK_ERROR_LIBRARY;
  size_t n = strnlen(handle->errlog, SHIM_LOG_CAP - 1);
  memcpy(log, handle->errlog, n);
  log[n] = '\0';
  return NVJITLINK_SUCCESS;
}

nvJitLinkResult nvJitLinkGetInfoLogSize(nvJitLinkHandle handle, size_t *size) {
  if (!handle || !handle->created || !size) return NVJITLINK_ERROR_LIBRARY;
  *size = strnlen(handle->infolog, SHIM_LOG_CAP - 1);
  return NVJITLINK_SUCCESS;
}

nvJitLinkResult nvJitLinkGetInfoLog(nvJitLinkHandle handle, char *log) {
  if (!handle || !handle->created || !log) return NVJITLINK_ERROR_LIBRARY;
  size_t n = strnlen(handle->infolog, SHIM_LOG_CAP - 1);
  memcpy(log, handle->infolog, n);
  log[n] = '\0';
  return NVJITLINK_SUCCESS;
}

nvJitLinkResult nvJitLinkGetLinkedCubinSize(nvJitLinkHandle handle, size_t *size) {
  if (!handle || !handle->created || !size) return NVJITLINK_ERROR_LIBRARY;
  if (!handle->completed) return NVJITLINK_ERROR_INVALID_INPUT;
  *size = handle->linked_size;
  return NVJITLINK_SUCCESS;
}

nvJitLinkResult nvJitLinkGetLinkedCubin(nvJitLinkHandle handle, void *cubin) {
  if (!handle || !handle->created || !cubin) return NVJITLINK_ERROR_LIBRARY;
  if (!handle->completed) return NVJITLINK_ERROR_INVALID_INPUT;
  memcpy(cubin, handle->linked, handle->linked_size);
  return NVJITLINK_SUCCESS;
}

/* ③ 死路门控：平台链接器单一镜像输出口，无 PTX/LTOIR 输出面 */
nvJitLinkResult nvJitLinkGetLinkedPtx(nvJitLinkHandle handle, char *ptx) {
  (void)handle; (void)ptx;
  return NVJITLINK_ERROR_NOT_FOUND;
}
nvJitLinkResult nvJitLinkGetLinkedPtxSize(nvJitLinkHandle handle, size_t *size) {
  (void)handle;
  if (size) *size = 0;
  return NVJITLINK_ERROR_NOT_FOUND;
}
nvJitLinkResult nvJitLinkGetLinkedLTOIR(nvJitLinkHandle handle, void *ltoir) {
  (void)handle; (void)ltoir;
  return NVJITLINK_ERROR_NOT_FOUND;
}
nvJitLinkResult nvJitLinkGetLinkedLTOIRSize(nvJitLinkHandle handle, size_t *size) {
  (void)handle;
  if (size) *size = 0;
  return NVJITLINK_ERROR_NOT_FOUND;
}

nvJitLinkResult nvJitLinkVersion(unsigned int *major, unsigned int *minor) {
  if (!major || !minor) return NVJITLINK_ERROR_NULL_INPUT;
  int maj = 0, min = 0;
  hcrtcResult r = hcrtcVersion(&maj, &min);
  if (r != HCRTC_SUCCESS) return NVJITLINK_ERROR_LIBRARY;
  *major = (unsigned)maj;
  *minor = (unsigned)min;
  return NVJITLINK_SUCCESS;
}

const char *nvJitLinkGetErrorString(nvJitLinkResult error) {
  switch (error) {
    case NVJITLINK_SUCCESS: return "NVJITLINK_SUCCESS";
    case NVJITLINK_ERROR_LIBRARY: return "NVJITLINK_ERROR_LIBRARY";
    case NVJITLINK_ERROR_NOT_FOUND: return "NVJITLINK_ERROR_NOT_FOUND";
    case NVJITLINK_ERROR_INTERNAL: return "NVJITLINK_ERROR_INTERNAL";
    case NVJITLINK_ERROR_INVALID_INPUT: return "NVJITLINK_ERROR_INVALID_INPUT";
    case NVJITLINK_ERROR_LTO_NOT_ENABLED:
      return "NVJITLINK_ERROR_LTO_NOT_ENABLED (Mars platform: LTOIR path gated)";
    case NVJITLINK_ERROR_UNRECOGNIZED_OPTION: return "NVJITLINK_ERROR_UNRECOGNIZED_OPTION";
    case NVJITLINK_ERROR_UNRECOGNIZED_ARCH: return "NVJITLINK_ERROR_UNRECOGNIZED_ARCH";
    case NVJITLINK_ERROR_NULL_INPUT: return "NVJITLINK_ERROR_NULL_INPUT";
    default: return "NVJITLINK_UNKNOWN_ERROR (Mars shim)";
  }
}