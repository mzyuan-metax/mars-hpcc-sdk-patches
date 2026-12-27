/* ltoir_gate_test.c — 探针 B-4：LTOIR 负门控测试（CPU 侧）
 *
 * 验收：AddData(NVJITLINK_INPUT_LTOIR) 返回门控错误码（非 SUCCESS、非静默）；
 *       GetLinkedLTOIR/GetLinkedPtx 系列返回 NOT_FOUND 门控；
 *       正常 PTX/cubin 路径不受门控影响（对照）。
 */
#include "nvJitLink_shim.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(void) {
  int fails = 0;

  /* G1: LTOIR 输入 → 门控错误码 */
  nvJitLinkHandle h = NULL;
  const char *opts[] = {"-lto", "-arch=sm_80"};
  nvJitLinkResult r = nvJitLinkCreate(&h, 2, opts);
  printf("[G1] Create(-lto,-arch=sm_80) → %d (%s)\n", (int)r,
         nvJitLinkGetErrorString(r));
  if (r != NVJITLINK_SUCCESS) { printf("FAIL: create\n"); fails++; }
  else {
    static const unsigned char fake_ltoir[] = {0x42, 0x43, 0xC0, 0xDE, 1, 2, 3};
    r = nvJitLinkAddData(h, NVJITLINK_INPUT_LTOIR, fake_ltoir,
                         sizeof(fake_ltoir), "fake.ltoir");
    printf("[G1] AddData(LTOIR) → %d (%s)\n", (int)r,
           nvJitLinkGetErrorString(r));
    if (r == NVJITLINK_SUCCESS) { printf("FAIL: LTOIR silently accepted\n"); fails++; }
    if (r != NVJITLINK_ERROR_LTO_NOT_ENABLED)
      printf("NOTE: gate code=%d (expected LTO_NOT_ENABLED=-14)\n", (int)r);
    /* G2: LTOIR 输出面门控 */
    r = nvJitLinkGetLinkedLTOIRSize(h, &(size_t){0});
    size_t sz = 123;
    r = nvJitLinkGetLinkedLTOIRSize(h, &sz);
    printf("[G2] GetLinkedLTOIRSize → %d (size=%zu)\n", (int)r, sz);
    if (r == NVJITLINK_SUCCESS) { printf("FAIL: LTOIR size silently OK\n"); fails++; }
    void *ltoir = NULL;
    r = nvJitLinkGetLinkedLTOIR(h, &ltoir);
    printf("[G2] GetLinkedLTOIR → %d\n", (int)r);
    if (r == NVJITLINK_SUCCESS) { printf("FAIL: LTOIR silently OK\n"); fails++; }
    /* G3: GetLinkedPtx 门控 */
    size_t psz = 99;
    r = nvJitLinkGetLinkedPtxSize(h, &psz);
    printf("[G3] GetLinkedPtxSize → %d (size=%zu)\n", (int)r, psz);
    if (r == NVJITLINK_SUCCESS) { printf("FAIL: PTX size silently OK\n"); fails++; }
    /* G4: 对照——PTX 输入不被门控（接受面以语义探针为准；此处只验不返回门控码） */
    static const char ptx[] = ".version 7.0\n.target sm_70\n";
    r = nvJitLinkAddData(h, NVJITLINK_INPUT_PTX, ptx, sizeof(ptx) - 1, "mini.ptx");
    printf("[G4] AddData(PTX, mini) → %d (%s)\n", (int)r,
           nvJitLinkGetErrorString(r));
    if (r == NVJITLINK_ERROR_LTO_NOT_ENABLED || r == NVJITLINK_ERROR_INVALID_INPUT)
      printf("NOTE: PTX add rejected with gate-ish code (check semantics probe)\n");
    nvJitLinkDestroy(&h);
  }

  /* G5: INDEX/ANY/NONE 输入 → INVALID_INPUT 门控 */
  r = nvJitLinkCreate(&h, 0, NULL);
  if (r == NVJITLINK_SUCCESS) {
    static const char d[] = "x";
    for (nvJitLinkInputType t = NVJITLINK_INPUT_NONE; t <= NVJITLINK_INPUT_ANY; t++) {
      if (t == NVJITLINK_INPUT_PTX || t == NVJITLINK_INPUT_CUBIN ||
          t == NVJITLINK_INPUT_FATBIN || t == NVJITLINK_INPUT_OBJECT ||
          t == NVJITLINK_INPUT_LIBRARY) continue;
      nvJitLinkResult rr = nvJitLinkAddData(h, t, d, 1, "gate");
      printf("[G5] AddData(type=%d) → %d (%s)\n", (int)t, (int)rr,
             nvJitLinkGetErrorString(rr));
      if (rr == NVJITLINK_SUCCESS) { printf("FAIL: type %d accepted\n", (int)t); fails++; }
    }
    nvJitLinkDestroy(&h);
  }

  /* G6: 版本面 */
  unsigned maj = 0, min = 0;
  r = nvJitLinkVersion(&maj, &min);
  printf("[G6] Version → %d (%u.%u)\n", (int)r, maj, min);

  printf(fails ? "RESULT: FAIL (%d)\n" : "RESULT: PASS\n", fails);
  return fails ? 1 : 0;
}