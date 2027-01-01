/* consumer_surface.c — 探针 D：消费方级 nvJitLink 面矩阵（生产化验证，CPU 段）
 *
 * 消费形态 = 安装态（--prefix 安装布局：include/nvJitLink.h 统一声明面 +
 * lib/libnvJitLink.so），验证面：
 *   1) 选项面显式接受/拒绝口径（-arch=sm_/compute_、-O 区间、-ftz/-verbose/
 *      -time/-lto 接受、未知选项/脏 arch → 对应错误码）；
 *   2) 错误码语义化（探针 B 实测行为为基线：内容嗅探拒绝/DeviceObject/Object
 *      拒绝 → INCORRECT_INPUT_TYPE；LTOIR → LTO_NOT_ENABLED；NONE/INDEX/ANY →
 *      INVALID_INPUT；GetLinkedPtx/LTOIR → NOT_FOUND；NULL → NULL_INPUT）；
 *   3) 零输入 Complete 成功（平台行为如实透传）；
 *   4) 日志面（GetErrorLog/GetInfoLog；-time info log 记录）；
 *   5) 真 NV PTX 文本拒绝（显式失败，无静默假成功）。
 * 预期值以生产化 shim 的映射表（族 README）为准；逐行打印 PASS/FAIL。
 * 注：Create 需设备语境（TargetFromContext）——本用例在真机跑（GPU 在位即可，
 * 无需空闲；kernel 执行不在本用例面内）。
 */
#include <nvJitLink.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int fails = 0;

static void check(const char *label, int got, int expect) {
  int ok = (got == expect);
  if (!ok) fails++;
  printf("%-52s rc=%-4d expect=%-4d %s\n", label, got, expect,
         ok ? "PASS" : "FAIL");
}

static nvJitLinkResult create_with(const char **opts, unsigned n,
                                   nvJitLinkHandle *out) {
  nvJitLinkHandle h = NULL;
  nvJitLinkResult r = nvJitLinkCreate(&h, n, opts);
  *out = h;
  return r;
}

int main(void) {
  /* ---- 1) Version ---- */
  unsigned maj = 9, min = 9;
  nvJitLinkResult r = nvJitLinkVersion(&maj, &min);
  check("Version", (int)r, (int)NVJITLINK_SUCCESS);
  printf("  (platform rtc version: %u.%u — 平台口径，非 NVIDIA CUDA 版本语义)\n",
         maj, min);

  /* ---- 2) 选项面：接受 ---- */
  nvJitLinkHandle h = NULL;
  const char *nopt[] = {};
  check("Create(no-options)", (int)create_with(nopt, 0, &h),
        (int)NVJITLINK_SUCCESS);
  if (h) nvJitLinkDestroy(&h);

  const char *o1[] = {"-arch=sm_80"};
  check("Create(-arch=sm_80)", (int)create_with(o1, 1, &h),
        (int)NVJITLINK_SUCCESS);
  if (h) nvJitLinkDestroy(&h);

  const char *o2[] = {"-arch=compute_75"};
  check("Create(-arch=compute_75)", (int)create_with(o2, 1, &h),
        (int)NVJITLINK_SUCCESS);
  if (h) nvJitLinkDestroy(&h);

  const char *o3[] = {"-arch=sm_500"};
  check("Create(-arch=sm_500)", (int)create_with(o3, 1, &h),
        (int)NVJITLINK_SUCCESS);
  if (h) nvJitLinkDestroy(&h);

  const char *o4[] = {"-O0", "-O1", "-O2", "-O3"};
  check("Create(-O0..-O3)", (int)create_with(o4, 4, &h),
        (int)NVJITLINK_SUCCESS);
  if (h) nvJitLinkDestroy(&h);

  const char *o5[] = {"-ftz"};
  check("Create(-ftz)", (int)create_with(o5, 1, &h),
        (int)NVJITLINK_SUCCESS);
  if (h) nvJitLinkDestroy(&h);

  const char *o6[] = {"-verbose"};
  check("Create(-verbose)", (int)create_with(o6, 1, &h),
        (int)NVJITLINK_SUCCESS);
  if (h) nvJitLinkDestroy(&h);

  const char *o7[] = {"-lto"};
  check("Create(-lto)", (int)create_with(o7, 1, &h),
        (int)NVJITLINK_SUCCESS);
  if (h) nvJitLinkDestroy(&h);

  const char *o8[] = {"-time"};
  check("Create(-time)", (int)create_with(o8, 1, &h),
        (int)NVJITLINK_SUCCESS);
  /* -time：平台无对应面 → info log 记录说明 */
  {
    size_t n = 0;
    nvJitLinkResult lr = nvJitLinkGetInfoLogSize(h, &n);
    char *buf = NULL;
    int noted = 0;
    if (lr == NVJITLINK_SUCCESS && n > 0) {
      buf = (char *)malloc(n + 1);
      if (buf && nvJitLinkGetInfoLog(h, buf) == NVJITLINK_SUCCESS)
        noted = (strstr(buf, "-time accepted") != NULL);
      free(buf);
    }
    check("  (-time info-log note)", noted ? 0 : 1, 0);
  }
  if (h) nvJitLinkDestroy(&h);

  /* ---- 3) 选项面：拒绝 ---- */
  const char *b1[] = {"-arch=smX"};
  check("Create(-arch=smX) dirty-arch", (int)create_with(b1, 1, &h),
        (int)NVJITLINK_ERROR_UNRECOGNIZED_ARCH);
  const char *b2[] = {"-arch=compute_12ab"};
  check("Create(-arch=compute_12ab) dirty", (int)create_with(b2, 1, &h),
        (int)NVJITLINK_ERROR_UNRECOGNIZED_ARCH);
  const char *b3[] = {"-O9"};
  check("Create(-O9) out-of-range", (int)create_with(b3, 1, &h),
        (int)NVJITLINK_ERROR_PARAMETER);
  const char *b4[] = {"-Ox"};
  check("Create(-Ox) non-digit", (int)create_with(b4, 1, &h),
        (int)NVJITLINK_ERROR_UNRECOGNIZED_OPTION);
  const char *b5[] = {"-bogus"};
  check("Create(-bogus) unknown", (int)create_with(b5, 1, &h),
        (int)NVJITLINK_ERROR_UNRECOGNIZED_OPTION);
  const char *b6[] = {"-w"};
  check("Create(-w) not-on-surface", (int)create_with(b6, 1, &h),
        (int)NVJITLINK_ERROR_UNRECOGNIZED_OPTION);
  const char *b7[] = {"-g"};
  check("Create(-g) not-on-surface", (int)create_with(b7, 1, &h),
        (int)NVJITLINK_ERROR_UNRECOGNIZED_OPTION);

  /* ---- 4) 输入类型门控 + 错误码语义化 ---- */
  check("Create(for-inputs)", (int)create_with(nopt, 0, &h),
        (int)NVJITLINK_SUCCESS);
  {
    char dummy[64] = {0};
    check("AddData(NULL-handle)",
          (int)nvJitLinkAddData(NULL, NVJITLINK_INPUT_PTX, dummy, 4, "x"),
          (int)NVJITLINK_ERROR_LIBRARY);
    check("AddData(LTOIR) gated DE-001",
          (int)nvJitLinkAddData(h, NVJITLINK_INPUT_LTOIR, dummy, 4, "ltoir"),
          (int)NVJITLINK_ERROR_LTO_NOT_ENABLED);
    check("AddData(NONE) gated",
          (int)nvJitLinkAddData(h, NVJITLINK_INPUT_NONE, dummy, 4, "none"),
          (int)NVJITLINK_ERROR_INVALID_INPUT);
    check("AddData(INDEX) gated",
          (int)nvJitLinkAddData(h, NVJITLINK_INPUT_INDEX, dummy, 4, "idx"),
          (int)NVJITLINK_ERROR_INVALID_INPUT);
    check("AddData(ANY) gated",
          (int)nvJitLinkAddData(h, NVJITLINK_INPUT_ANY, dummy, 4, "any"),
          (int)NVJITLINK_ERROR_INVALID_INPUT);
    check("AddData(PTX, NULL data)",
          (int)nvJitLinkAddData(h, NVJITLINK_INPUT_PTX, NULL, 100, "null"),
          (int)NVJITLINK_ERROR_NULL_INPUT);
    /* 探针 B 清单 1 基线：DeviceObject/Object 输入拒绝（平台 hcError 200 →
     * 语义化 INCORRECT_INPUT_TYPE）；真 NV PTX 文本内容嗅探拒绝（显式失败） */
    check("AddData(CUBIN, garbage) sniff-reject",
          (int)nvJitLinkAddData(h, NVJITLINK_INPUT_CUBIN, dummy, 4, "cubin"),
          (int)NVJITLINK_ERROR_INCORRECT_INPUT_TYPE);
    check("AddData(OBJECT, garbage) sniff-reject",
          (int)nvJitLinkAddData(h, NVJITLINK_INPUT_OBJECT, dummy, 4, "obj"),
          (int)NVJITLINK_ERROR_INCORRECT_INPUT_TYPE);
    static const char ptx[] =
        ".version 8.0\n.target sm_75\n.address_size 64\n"
        ".visible .entry k() { ret; }\n";
    check("AddData(PTX, real NV PTX text) rejected",
          (int)nvJitLinkAddData(h, NVJITLINK_INPUT_PTX, ptx, sizeof(ptx) - 1,
                                "real_ptx"),
          (int)NVJITLINK_ERROR_INCORRECT_INPUT_TYPE);
  }

  /* ---- 5) 零输入 Complete + 输出面门控 ---- */
  check("Complete(zero inputs) platform-behavior",
        (int)nvJitLinkComplete(h), (int)NVJITLINK_SUCCESS);
  {
    size_t cs = 0;
    check("GetLinkedCubinSize(after zero-input Complete)",
          (int)nvJitLinkGetLinkedCubinSize(h, &cs),
          (int)NVJITLINK_SUCCESS);
    printf("  (zero-input linked size=%zu — 平台空链接行为，如实记录)\n", cs);
  }
  check("GetLinkedPtx gated NOT_FOUND",
        (int)nvJitLinkGetLinkedPtx(h, NULL),
        (int)NVJITLINK_ERROR_NOT_FOUND);
  check("GetLinkedPtxSize gated NOT_FOUND",
        (int)nvJitLinkGetLinkedPtxSize(h, NULL),
        (int)NVJITLINK_ERROR_NOT_FOUND);
  check("GetLinkedLTOIR gated NOT_FOUND",
        (int)nvJitLinkGetLinkedLTOIR(h, NULL),
        (int)NVJITLINK_ERROR_NOT_FOUND);
  check("GetLinkedLTOIRSize gated NOT_FOUND",
        (int)nvJitLinkGetLinkedLTOIRSize(h, NULL),
        (int)NVJITLINK_ERROR_NOT_FOUND);

  /* ---- 6) 日志面 + Destroy ---- */
  {
    size_t es = 0, is = 0;
    check("GetErrorLogSize", (int)nvJitLinkGetErrorLogSize(h, &es),
          (int)NVJITLINK_SUCCESS);
    check("GetInfoLogSize", (int)nvJitLinkGetInfoLogSize(h, &is),
          (int)NVJITLINK_SUCCESS);
  }
  check("Destroy", (int)nvJitLinkDestroy(&h), (int)NVJITLINK_SUCCESS);
  check("Destroy(double) NULL_INPUT", (int)nvJitLinkDestroy(&h),
        (int)NVJITLINK_ERROR_NULL_INPUT);

  /* ---- 7) GetErrorString 面 ---- */
  check("GetErrorString(SUCCESS) non-null",
        nvJitLinkGetErrorString(NVJITLINK_SUCCESS) ? 0 : 1, 0);
  check("GetErrorString(LTO_NOT_ENABLED) mentions gate",
        strstr(nvJitLinkGetErrorString(NVJITLINK_ERROR_LTO_NOT_ENABLED),
               "gated") ? 0 : 1,
        0);

  printf("\n== consumer_surface: %s (fails=%d) ==\n",
         fails == 0 ? "ALL PASS" : "HAS FAILURES", fails);
  return fails == 0 ? 0 : 1;
}