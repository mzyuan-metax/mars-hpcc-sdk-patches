/* wnvrtc_dlto_probe.c — 探针 B-6：wnvrtc -dlto 支持面探测（复核清单 5，CPU 侧）
 *
 * 背景：cupy getLTOIR 被 CUDA≥12.0 版本门拒（平台报 11060）——本探测绕过版本门
 * 直接调 wnvrtc*（libruntime_cu.so，dlopen）验证 -dlto 选项实际行为：
 *   W1  wnvrtcVersion（桥版本面）
 *   W2  编译 × {-dlto 无, -dlto 有, -dlto + --relocatable-device-code=true}
 *   W3  编译产物面：GetPTX / GetCUBIN / GetNVVM（桥内均映射 mcrtcGetBitcode——
 *       输出口 magic 定性，判「有无独立 LTOIR 通道」）
 * 纪律：dlopen 只读、不建上下文、不占 GPU。
 */
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef void *nvrtcProgram_t;
typedef int (*fn_Version)(int *, int *);
typedef int (*fn_Create)(nvrtcProgram_t *, const char *, const char *, int,
                         const char *const *, const char *const *);
typedef int (*fn_Compile)(nvrtcProgram_t, int, const char *const *);
typedef int (*fn_GetSize)(nvrtcProgram_t, size_t *);
typedef int (*fn_Get)(nvrtcProgram_t, char *);
typedef int (*fn_LogSize)(nvrtcProgram_t, size_t *);
typedef int (*fn_Log)(nvrtcProgram_t, char *);
typedef int (*fn_Destroy)(nvrtcProgram_t *);

static const char *kSrc =
    "extern \"C\" __global__ void k(const float *a, float *b, int n) {\n"
    "  int i = blockIdx.x * blockDim.x + threadIdx.x;\n"
    "  if (i < n) b[i] = a[i] * 2.0f;\n"
    "}\n";

static void magic(const char *p, size_t n) {
  if (n < 4) { printf("(tiny)\n"); return; }
  if ((unsigned char)p[0] == 0x7f && p[1] == 'E') printf("ELF\n");
  else if ((unsigned char)p[0] == 'B' && (unsigned char)p[1] == 'C' &&
           (unsigned char)p[2] == 0xC0) printf("LLVM-BC\n");
  else if (strstr(p, ".version") || (p[0] == '/' && p[1] == '/')) printf("PTX-TEXT\n");
  else printf("OTHER(%.8s)\n", p);
}

int main(void) {
  void *lib = dlopen("libruntime_cu.so", RTLD_NOW | RTLD_LOCAL);
  if (!lib) lib = dlopen("/opt/hpcc/lib/libruntime_cu.so", RTLD_NOW | RTLD_LOCAL);
  if (!lib) lib = dlopen("/opt/hpcc/lib64/libruntime_cu.so", RTLD_NOW | RTLD_LOCAL);
  if (!lib) { printf("FAIL: dlopen libruntime_cu: %s\n", dlerror()); return 1; }
  printf("[W0] dlopen libruntime_cu OK\n");

  fn_Version fVersion = dlsym(lib, "wnvrtcVersion");
  fn_Create fCreate = dlsym(lib, "wnvrtcCreateProgram");
  fn_Compile fCompile = dlsym(lib, "wnvrtcCompileProgram");
  fn_Get fGetPTX = dlsym(lib, "wnvrtcGetPTX");
  fn_GetSize fPTXSize = dlsym(lib, "wnvrtcGetPTXSize");
  fn_Get fCUBIN = dlsym(lib, "wnvrtcGetCUBIN");
  fn_GetSize fCUBINSize = dlsym(lib, "wnvrtcGetCUBINSize");
  fn_Get fNVVM = dlsym(lib, "wnvrtcGetNVVM");
  fn_GetSize fNVVMSize = dlsym(lib, "wnvrtcGetNVVMSize");
  fn_LogSize fLogSize = dlsym(lib, "wnvrtcGetProgramLogSize");
  fn_Log fLog = dlsym(lib, "wnvrtcGetProgramLog");
  fn_Destroy fDestroy = dlsym(lib, "wnvrtcDestroyProgram");
  if (!fVersion || !fCreate || !fCompile || !fDestroy) {
    printf("FAIL: missing wnvrtc syms\n"); return 1;
  }

  int maj = -1, min = -1;
  int r = fVersion(&maj, &min);
  printf("[W1] wnvrtcVersion rc=%d ver=%d.%d\n", r, maj, min);

  struct trial { const char *tag; const char *opts[2]; int n; };
  struct trial trials[3] = {
    {"no-dlto",  {NULL, NULL}, 0},
    {"-dlto",    {"-dlto", NULL}, 1},
    {"-dlto+rdc", {"-dlto", "--relocatable-device-code=true"}, 2},
  };

  for (int t = 0; t < 3; t++) {
    nvrtcProgram_t prog = NULL;
    r = fCreate(&prog, kSrc, "dlto_probe.cu", 0, NULL, NULL);
    if (r != 0) { printf("[W2/%s] Create rc=%d\n", trials[t].tag, r); continue; }
    r = fCompile(prog, trials[t].n, trials[t].opts);
    size_t logsz = 0;
    if (fLogSize) fLogSize(prog, &logsz);
    char *log = logsz ? calloc(logsz + 1, 1) : NULL;
    if (log && fLog) fLog(prog, log);
    printf("[W2/%s] Compile rc=%d log=%.160s\n", trials[t].tag, r, log ? log : "");
    free(log);
    if (r != 0) { fDestroy(&prog); continue; }
    /* W3: 三个输出口 magic 定性（桥内同映射 mcrtcGetBitcode——验证是否同一产物） */
    if (fPTXSize && fGetPTX) {
      size_t sz = 0;
      if (fPTXSize(prog, &sz) == 0 && sz > 0 && sz < (64u << 20)) {
        char *b = calloc(sz + 1, 1);
        if (b && fGetPTX(prog, b) == 0) { printf("[W3/%s] GetPTX size=%zu magic: ", trials[t].tag, sz); magic(b, sz); free(b); }
        else free(b);
      } else printf("[W3/%s] GetPTX size=%zu (unavailable)\n", trials[t].tag, sz);
    }
    if (fCUBINSize && fCUBIN) {
      size_t sz = 0;
      if (fCUBINSize(prog, &sz) == 0 && sz > 0 && sz < (64u << 20)) {
        char *b = calloc(sz + 1, 1);
        if (b && fCUBIN(prog, b) == 0) { printf("[W3/%s] GetCUBIN size=%zu magic: ", trials[t].tag, sz); magic(b, sz); free(b); }
        else free(b);
      } else printf("[W3/%s] GetCUBIN size=%zu (unavailable)\n", trials[t].tag, sz);
    }
    if (fNVVMSize && fNVVM) {
      size_t sz = 0;
      if (fNVVMSize(prog, &sz) == 0 && sz > 0 && sz < (64u << 20)) {
        char *b = calloc(sz + 1, 1);
        if (b && fNVVM(prog, b) == 0) { printf("[W3/%s] GetNVVM size=%zu magic: ", trials[t].tag, sz); magic(b, sz); free(b); }
        else free(b);
      } else printf("[W3/%s] GetNVVM size=%zu (unavailable)\n", trials[t].tag, sz);
    }
    fDestroy(&prog);
  }

  printf("[done] wnvrtc -dlto probe complete\n");
  return 0;
}