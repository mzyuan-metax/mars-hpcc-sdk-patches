/* e2e_minimal.c — 探针 B-3：端到端最小用例（GPU 段）
 *
 * 链路：hcrtc 编译（vecadd kernel）→ bitcode → shim nvJitLinkAddData(PTX)
 *       → nvJitLinkComplete → GetLinkedCubin → hcModuleLoadData →
 *       hcModuleGetFunction → hcLaunchKernel → 数值对拍。
 * 纪律：--devnum 钉卡（HPCC_VISIBLE_DEVICES 外层限制 + hcSetDevice）、
 *       复跑 ≥2 次由外层脚本承载、nmi-breaker 伴跑、gpu-run 排队。
 */
#include "nvJitLink_shim.h"
#include <hcr/hc_runtime.h>
#include <hcr/hcrtc.h>

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK_HC(call)                                                          \
  do {                                                                         \
    hcError_t e_ = (call);                                                     \
    if (e_ != hcSuccess) {                                                     \
      fprintf(stderr, "FAIL %s: %s\n", #call, hcGetErrorString(e_));           \
      exit(2);                                                                 \
    }                                                                          \
  } while (0)

static const char *kSrc =
    "extern \"C\" __global__ void vecadd(const float *a, const float *b, "
    "float *c, int n) {\n"
    "  int i = blockIdx.x * blockDim.x + threadIdx.x;\n"
    "  if (i < n) c[i] = a[i] + b[i];\n"
    "}\n";

int main(int argc, char **argv) {
  int n = 1 << 16; /* 65536 elements */
  int dev = 0;
  if (argc > 1) dev = atoi(argv[1]);

  /* 0) 设备上下文（TargetFromContext 映射需要 current context） */
  CHECK_HC(hcSetDevice(dev));
  int cc_major = 0, cc_minor = 0;
  CHECK_HC(hcDeviceGetAttribute(&cc_major, hcDeviceAttributeComputeCapabilityMajor, dev));
  CHECK_HC(hcDeviceGetAttribute(&cc_minor, hcDeviceAttributeComputeCapabilityMinor, dev));
  printf("[e2e] device=%d CC=%d.%d\n", dev, cc_major, cc_minor);

  /* 1) rtc 编译 vecadd → bitcode */
  hcrtcProgram prog = NULL;
  hcrtcResult r = hcrtcCreateProgram(&prog, kSrc, "e2e_vecadd.cu", 0, NULL, NULL);
  if (r != HCRTC_SUCCESS) { fprintf(stderr, "FAIL hcrtcCreateProgram %d\n", r); return 2; }
  const char *copts[] = {"-xhpcc"};
  r = hcrtcCompileProgram(prog, 1, copts);
  if (r != HCRTC_SUCCESS) {
    size_t ls = 0; hcrtcGetProgramLogSize(prog, &ls);
    char *log = ls ? calloc(ls + 1, 1) : NULL;
    if (log) hcrtcGetProgramLog(prog, log);
    fprintf(stderr, "FAIL hcrtcCompileProgram %d log=%.300s\n", r, log ? log : "");
    return 2;
  }
  size_t bcsz = 0;
  {
    hcrtcResult rr = hcrtcGetBitcodeSize(prog, &bcsz);
    if (rr != HCRTC_SUCCESS || bcsz == 0) {
      fprintf(stderr, "FAIL bitcode size %d/%zu\n", rr, bcsz); return 2;
    }
  }
  char *bc = malloc(bcsz);
  hcrtcGetBitcode(prog, bc);
  hcrtcDestroyProgram(&prog);
  printf("[e2e] rtc bitcode size=%zu magic=%.4s\n", bcsz, bc);

  /* 2) shim nvJitLink：Create → AddData(PTX) → Complete → GetLinkedCubin */
  char archbuf[32];
  snprintf(archbuf, sizeof(archbuf), "-arch=sm_%d%d", cc_major, cc_minor);
  const char *lopts[] = {archbuf};
  nvJitLinkHandle h = NULL;
  nvJitLinkResult nr = nvJitLinkCreate(&h, 1, lopts);
  if (nr != NVJITLINK_SUCCESS) {
    fprintf(stderr, "FAIL nvJitLinkCreate %d (%s)\n", nr,
            nvJitLinkGetErrorString(nr));
    return 2;
  }
  nr = nvJitLinkAddData(h, NVJITLINK_INPUT_PTX, bc, bcsz, "vecadd.ptx");
  if (nr != NVJITLINK_SUCCESS) {
    fprintf(stderr, "FAIL nvJitLinkAddData %d (%s)\n", nr,
            nvJitLinkGetErrorString(nr));
    nvJitLinkDestroy(&h);
    return 2;
  }
  nr = nvJitLinkComplete(h);
  if (nr != NVJITLINK_SUCCESS) {
    size_t esz = 0;
    nvJitLinkGetErrorLogSize(h, &esz);
    char *elog = esz ? calloc(esz + 1, 1) : NULL;
    if (elog) nvJitLinkGetErrorLog(h, elog);
    fprintf(stderr, "FAIL nvJitLinkComplete %d (%s) errlog=%.300s\n", nr,
            nvJitLinkGetErrorString(nr), elog ? elog : "(none)");
    free(elog);
    nvJitLinkDestroy(&h);
    return 2;
  }
  size_t csz = 0;
  nr = nvJitLinkGetLinkedCubinSize(h, &csz);
  if (nr != NVJITLINK_SUCCESS || csz == 0) {
    fprintf(stderr, "FAIL GetLinkedCubinSize %d/%zu\n", nr, csz);
    nvJitLinkDestroy(&h);
    return 2;
  }
  void *cubin = malloc(csz);
  nr = nvJitLinkGetLinkedCubin(h, cubin);
  nvJitLinkDestroy(&h);
  if (nr != NVJITLINK_SUCCESS) {
    fprintf(stderr, "FAIL GetLinkedCubin %d\n", nr); return 2;
  }
  printf("[e2e] linked cubin size=%zu magic=%.4s\n", csz, (char *)cubin);

  /* 3) 模块加载 + 函数提取 */
  hcModule_t mod = NULL;
  CHECK_HC(hcModuleLoadData(&mod, cubin));
  hcFunction_t fn = NULL;
  CHECK_HC(hcModuleGetFunction(&fn, mod, "vecadd"));

  /* 4) 内存 + launch + 对拍 */
  float *ha = malloc(n * sizeof(float)), *hb = malloc(n * sizeof(float));
  float *hc = malloc(n * sizeof(float));
  for (int i = 0; i < n; i++) { ha[i] = (float)i * 0.5f; hb[i] = (float)(n - i) * 0.25f; }
  float *da, *db, *dc;
  CHECK_HC(hcMalloc((void **)&da, n * sizeof(float)));
  CHECK_HC(hcMalloc((void **)&db, n * sizeof(float)));
  CHECK_HC(hcMalloc((void **)&dc, n * sizeof(float)));
  CHECK_HC(hcMemcpy(da, ha, n * sizeof(float), hcMemcpyHostToDevice));
  CHECK_HC(hcMemcpy(db, hb, n * sizeof(float), hcMemcpyHostToDevice));

  int threads = 256;
  int blocks = (n + threads - 1) / threads;
  void *args[4] = {&da, &db, &dc, &n};
  CHECK_HC(hcModuleLaunchKernel(fn, (unsigned)blocks, 1, 1, (unsigned)threads, 1, 1,
                                0, (hcStream_t)0, args, NULL));
  CHECK_HC(hcDeviceSynchronize());

  CHECK_HC(hcMemcpy(hc, dc, n * sizeof(float), hcMemcpyDeviceToHost));
  int bad = 0;
  float maxerr = 0.0f;
  for (int i = 0; i < n; i++) {
    float expect = ha[i] + hb[i];
    float err = fabsf(hc[i] - expect);
    if (err > maxerr) maxerr = err;
    if (err > 1e-3f) bad++;
  }
  printf("[e2e] n=%d mismatches=%d maxerr=%.3e sample: c[0]=%.4f expect=%.4f\n",
         n, bad, maxerr, hc[0], ha[0] + hb[0]);

  CHECK_HC(hcFree(da)); CHECK_HC(hcFree(db)); CHECK_HC(hcFree(dc));
  CHECK_HC(hcModuleUnload(mod));
  free(ha); free(hb); free(hc); free(bc); free(cubin);

  if (bad == 0) { printf("RESULT: PASS\n"); return 0; }
  printf("RESULT: FAIL (mismatches=%d)\n", bad);
  return 1;
}