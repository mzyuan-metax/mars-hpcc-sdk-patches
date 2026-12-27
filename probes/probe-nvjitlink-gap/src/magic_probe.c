/* magic_probe.c — 探针 B 补充：「bitcode」容器格式直接证据（复核清单 2，CPU 侧）
 *
 * M1: hcrtc 编译输出（rtc bitcode）头 32 字节 hex + size
 * M2: SDK kernellib.bc 经 hcLinkAddData(Bitcode)+Complete 的输出头 32 字节 hex + size
 * M3: hcrtc 输入侧反向验证——rtc 能否直接吃 .ll/.bc（与探针 C1 结论交叉）
 * 判读：ELF=7f454c46 / LLVM-BC=4243c0de / PTX=2f2f...（文本）/ 其他=平台专有容器
 */
#define _GNU_SOURCE
#include <hcr/hc_runtime.h>
#include <hcr/hcrtc.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void hexdump_head(const char *tag, const unsigned char *p, size_t n) {
  size_t m = n < 32 ? n : 32;
  printf("%s size=%zu head=", tag, n);
  for (size_t i = 0; i < m; i++) printf("%02x", p[i]);
  printf("\n");
  /* 可读性辅助：前 64 字节可打印字符预览 */
  size_t q = n < 64 ? n : 64;
  printf("%s  preview: ", tag);
  for (size_t i = 0; i < q; i++) putchar((p[i] >= 0x20 && p[i] < 0x7f) ? p[i] : '.');
  printf("\n");
}

static const char *kSrc =
    "extern \"C\" __global__ void mk(const float *a, float *b, int n) {\n"
    "  int i = blockIdx.x * blockDim.x + threadIdx.x;\n"
    "  if (i < n) b[i] = a[i];\n"
    "}\n";

int main(void) {
  /* M1: rtc 输出容器 */
  hcrtcProgram prog = NULL;
  if (hcrtcCreateProgram(&prog, kSrc, "magic.cu", 0, NULL, NULL) != HCRTC_SUCCESS) {
    printf("[M1] create failed\n"); return 1;
  }
  const char *copts[] = {"-xhpcc"};
  hcrtcResult r = hcrtcCompileProgram(prog, 1, copts);
  if (r != HCRTC_SUCCESS) {
    size_t ls = 0; hcrtcGetProgramLogSize(prog, &ls);
    char *log = ls ? calloc(ls + 1, 1) : NULL;
    if (log) hcrtcGetProgramLog(prog, log);
    printf("[M1] compile rc=%d log=%.200s\n", r, log ? log : "");
    return 1;
  }
  size_t bcsz = 0;
  hcrtcGetBitcodeSize(prog, &bcsz);
  char *bc = malloc(bcsz);
  hcrtcGetBitcode(prog, bc);
  hcrtcDestroyProgram(&prog);
  hexdump_head("[M1] rtc-bitcode", (unsigned char *)bc, bcsz);

  /* M2: kernellib.bc → hcLink → 输出容器 */
  FILE *f = fopen("/opt/hpcc/lib/hpcc_htcore1000_kernellib.bc", "rb");
  if (!f) { printf("[M2] kernellib open failed\n"); free(bc); return 1; }
  fseek(f, 0, SEEK_END); long nsz = ftell(f); fseek(f, 0, SEEK_SET);
  char *kl = malloc(nsz);
  if (fread(kl, 1, nsz, f) != (size_t)nsz) { printf("[M2] read failed\n"); }
  fclose(f);
  hexdump_head("[M2] sdk-kernellib-bc(in)", (unsigned char *)kl, nsz);

  hcLinkState_t st = NULL;
  hcError_t e = hcLinkCreate(0, NULL, NULL, &st);
  if (e != hcSuccess) { printf("[M2] hcLinkCreate rc=%d\n", e); }
  else {
    e = hcLinkAddData(st, hcJitInputBitcode, kl, nsz, "kernellib", 0, NULL, NULL);
    if (e != hcSuccess) printf("[M2] AddData rc=%d\n", e);
    else {
      void *img = NULL; size_t imgsz = 0;
      e = hcLinkComplete(st, &img, &imgsz);
      if (e != hcSuccess) printf("[M2] Complete rc=%d\n", e);
      else hexdump_head("[M2] link-out", (unsigned char *)img, imgsz);
    }
    hcLinkDestroy(st);
  }

  /* M2b: rtc-bitcode 也过一遍 hcLink（e2e 主路径的容器取证） */
  st = NULL;
  e = hcLinkCreate(0, NULL, NULL, &st);
  if (e == hcSuccess) {
    e = hcLinkAddData(st, hcJitInputBitcode, bc, bcsz, "rtc", 0, NULL, NULL);
    if (e == hcSuccess) {
      void *img = NULL; size_t imgsz = 0;
      e = hcLinkComplete(st, &img, &imgsz);
      if (e == hcSuccess) hexdump_head("[M2b] rtc-link-out", (unsigned char *)img, imgsz);
      else printf("[M2b] Complete rc=%d\n", e);
    } else printf("[M2b] AddData rc=%d\n", e);
    hcLinkDestroy(st);
  }

  free(bc); free(kl);
  printf("[done] magic probe complete\n");
  return 0;
}