/* nvjitlink_shim.c — libnvJitLink.so 实现（生产化形态，GAPS #24 ②段补丁族）
 *
 * 路线：直链 libhcruntime 原生面（hcLink 与 hcrtc 族，CN_V02 文档面）——推荐路线。
 * 声明面：统一桩头 patches/mars-compat-headers/nvJitLink.h（官方枚举 + 纯声明，
 *       经 src/nvJitLink_shim.h 转发）——桩头与 shim 逐符号一致（官方面契约）。
 * 输入映射（探针 B 核定）：官方 nvJitLinkInputType → hcJitInputType：
 *       CUBIN→DeviceObject、PTX→Bitcode、FATBIN→Fatbinary、OBJECT→Object、
 *       LIBRARY→Library（桥先例 CU_JIT_INPUT_PTX→MC_JIT_INPUT_BITCODE）。
 * 门控（③ 死路配方，DE-001/DE-002/DE-004）：
 *       LTOIR 输入 → NVJITLINK_ERROR_LTO_NOT_ENABLED（-lto 选项本身接受但
 *       无实效面——探针 B 清单 4 实测如实记录）；
 *       NONE/INDEX/ANY 输入 → NVJITLINK_ERROR_INVALID_INPUT（平台无对应类型）；
 *       GetLinkedPtx/GetLinkedLTOIR 系列 → NVJITLINK_ERROR_NOT_FOUND
 *       （平台链接器单一镜像输出口，无 PTX/LTOIR 输出面）。
 * 选项面（显式接受/拒绝口径，映射表入族 README）：
 *       -arch=sm_NN / -arch=compute_NN：格式校验（非法→UNRECOGNIZED_ARCH）；
 *         实际 target 走 hcJitOptionTargetFromContext——平台无公开显式 target
 *         枚举、sm 编号空间与平台 arch（hcrtc 原生 [500,1100]）非 1:1，
 *         **不伪造 NVIDIA arch 映射**（探针 B 清单 3 核定）；
 *       -lto → hcJitOptionLto=1（接受；LTOIR 输入仍门控——DE-001）；
 *       -O<N>：N∈[0,3]（官方区间）→ hcJitOptionOptimizationLevel=N 透传
 *         （平台接受，探针 B 清单 4）；区间外 → NVJITLINK_ERROR_PARAMETER；
 *       -verbose → hcJitOptionLogVerbose=1；
 *       -ftz → hcJitOptionFtz=1 透传（平台选项面在位）；
 *       -time：接受（官方语义=计时入 info log）；平台无对应面 → info log
 *         记录说明（不伪造计时输出）；
 *       其余未知选项 → NVJITLINK_ERROR_UNRECOGNIZED_OPTION。
 * 错误码语义化（探针 B 实测行为为基线，映射表入族 README）：
 *       hcSuccess→SUCCESS；hcErrorInvalidValue→INVALID_INPUT；
 *       hcErrorInvalidKernelImage(200，内容嗅探拒绝/DeviceObject/Object 拒绝)
 *       →INCORRECT_INPUT_TYPE；hcErrorFileNotFound(301)→NOT_FOUND；
 *       其余→INTERNAL（平台错误码面窄，语义最贴切原则、不过度设计）。
 * 日志：Create 时注入 Error/InfoLogBuffer（官方 GetErrorLog/GetInfoLog 语义）。
 * 版本：nvJitLinkVersion 以 hcrtcVersion 为源（平台 rtc 版本；NVIDIA CUDA 版本
 *       语义不适用——如实记录，不伪造）。
 * 零输入 Complete：平台实测成功（空链接无报错，探针 B 清单 1）——如实透传，
 *       不额外门控（官方语义亦未定义）。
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
  /* 选项解析结果（hc 选项数组的值源——struct 堆分配，存活至 Destroy，
   * 满足 hcLinkCreate「optionValues 须存活至 state 生命周期」契约） */
  int arch_sm;          /* -arch=sm_NN/compute_NN 的 NN（0=未指定；仅格式面） */
  int lto;
  int verbose;
  int time_flag;
  int opt_level;        /* -O<N>（-1=未指定） */
  int ftz;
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
  /* hc 选项数组（Create 解析后构建） */
  hcJitOption hcopts[16];
  void *hcvals[16];
  int hnOpts;
};

/* 错误码语义化映射（探针 B 实测行为为基线；平台错误码面窄——映射面最贴切，
 * 不过度设计：三个语义对应 + INTERNAL 兜底） */
static nvJitLinkResult map_hc(hcError_t e) {
  switch (e) {
    case hcSuccess:                 return NVJITLINK_SUCCESS;
    case hcErrorInvalidValue:       return NVJITLINK_ERROR_INVALID_INPUT;
    case hcErrorInvalidKernelImage: return NVJITLINK_ERROR_INCORRECT_INPUT_TYPE;
    case hcErrorFileNotFound:       return NVJITLINK_ERROR_NOT_FOUND;
    default:                        return NVJITLINK_ERROR_INTERNAL;
  }
}

static void info_append(struct nvJitLink *h, const char *s) {
  size_t n = strlen(s);
  if (h->infolog_len + n >= SHIM_LOG_CAP - 1) return;
  memcpy(h->infolog + h->infolog_len, s, n);
  h->infolog_len += n;
  h->infolog[h->infolog_len] = '\0';
}

/* -arch= 值解析：sm_NN / compute_NN（官方两种形式）；返回 NN（>0）或 -1（非法） */
static int parse_arch_value(const char *v) {
  if (strncmp(v, "sm_", 3) == 0) v += 3;
  else if (strncmp(v, "compute_", 8) == 0) v += 8;
  else return -1;
  /* 纯数字校验（拒绝 sm_12ab 类脏值） */
  if (*v < '0' || *v > '9') return -1;
  for (const char *p = v; *p; p++)
    if (*p < '0' || *p > '9') return -1;
  int nn = atoi(v);
  return (nn > 0) ? nn : -1;
}

nvJitLinkResult nvJitLinkCreate(nvJitLinkHandle *handle, unsigned int numOptions,
                                const char *const *options) {
  if (!handle) return NVJITLINK_ERROR_NULL_INPUT;
  *handle = NULL;
  struct nvJitLink *h = calloc(1, sizeof(*h));
  if (!h) return NVJITLINK_ERROR_LIBRARY;
  h->opt_level = -1;

  /* 选项解析（显式接受/拒绝面见文件头注与族 README 映射表） */
  for (unsigned i = 0; i < numOptions; i++) {
    const char *o = options[i];
    if (!o) continue;
    if (strncmp(o, "-arch=", 6) == 0) {
      int nn = parse_arch_value(o + 6);
      if (nn < 0) { free(h); return NVJITLINK_ERROR_UNRECOGNIZED_ARCH; }
      h->arch_sm = nn; /* 仅格式面记录；实际 target 走 TargetFromContext（不伪造） */
    } else if (strcmp(o, "-lto") == 0) {
      h->lto = 1;
    } else if (strcmp(o, "-verbose") == 0) {
      h->verbose = 1;
    } else if (strcmp(o, "-time") == 0) {
      h->time_flag = 1;
    } else if (strcmp(o, "-ftz") == 0) {
      h->ftz = 1;
    } else if (strncmp(o, "-O", 2) == 0) {
      const char *v = o + 2;
      if (*v < '0' || *v > '9') { free(h); return NVJITLINK_ERROR_UNRECOGNIZED_OPTION; }
      int n = atoi(v);
      for (const char *p = v; *p; p++)
        if (*p < '0' || *p > '9') { free(h); return NVJITLINK_ERROR_UNRECOGNIZED_OPTION; }
      if (n < 0 || n > 3) { free(h); return NVJITLINK_ERROR_PARAMETER; }
      h->opt_level = n;
    } else {
      free(h);
      return NVJITLINK_ERROR_UNRECOGNIZED_OPTION;
    }
  }

  /* 构建 hc 选项：日志缓冲必注入；解析结果透传（值源=struct 字段） */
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
    h->hcopts[h->hnOpts] = hcJitOptionLto;
    h->hcvals[h->hnOpts++] = &h->lto;
  }
  if (h->verbose) {
    h->hcopts[h->hnOpts] = hcJitOptionLogVerbose;
    h->hcvals[h->hnOpts++] = &h->verbose;
  }
  if (h->opt_level >= 0) {
    h->hcopts[h->hnOpts] = hcJitOptionOptimizationLevel;
    h->hcvals[h->hnOpts++] = &h->opt_level;
  }
  if (h->ftz) {
    h->hcopts[h->hnOpts] = hcJitOptionFtz;
    h->hcvals[h->hnOpts++] = &h->ftz;
  }
  {
    static int tfc_val = 1; /* 平台无公开显式 target 枚举——TargetFromContext 路线 */
    h->hcopts[h->hnOpts] = hcJitOptionTargetFromContext;
    h->hcvals[h->hnOpts++] = &tfc_val;
  }

  /* -time：平台无对应面——info log 如实记录（不伪造计时输出） */
  if (h->time_flag)
    info_append(h, "[Mars shim] -time accepted; platform linker has no timing output surface.\n");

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
    case NVJITLINK_INPUT_LTOIR:   return NVJITLINK_ERROR_LTO_NOT_ENABLED; /* ③ 门控 DE-001 */
    default:                      return NVJITLINK_ERROR_INVALID_INPUT;   /* NONE/INDEX/ANY */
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
    case NVJITLINK_ERROR_INCORRECT_INPUT_TYPE:
      return "NVJITLINK_ERROR_INCORRECT_INPUT_TYPE";
    case NVJITLINK_ERROR_PARAMETER: return "NVJITLINK_ERROR_PARAMETER";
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