/* probe_a_consumer.cpp — nvJitLink 最小消费形态（jitLto 样例族编译期/运行期基线）
 *
 * 消费面 = cuda-samples 4_CUDA_Libraries/jitLto 的 nvJitLink 调用子集：
 *   Version / Create(-lto, -arch) / AddData(NVJITLINK_INPUT_LTOIR) / Complete /
 *   GetLinkedCubinSize / Destroy
 * 纯 host C++（对齐上游 project(jitLto LANGUAGES CXX)），无设备代码、不涉 GPU。
 *
 * 三态用法：
 *   A1 无头桩：直接编译 → 预期 nvJitLink.h file not found（复现台账）
 *   A2 头桩在位：-I <mars-compat-headers> 编译过；-lnvJitLink 链接 → 预期失败
 *   A3 inline 桩不链接路径：编译过 + 运行 → 预期各调用返回 ERROR_LIBRARY(-2)
 */
#include <cstdio>
#include <nvJitLink.h>

int main() {
  unsigned maj = 0, min = 0;
  nvJitLinkResult r = nvJitLinkVersion(&maj, &min);
  printf("nvJitLinkVersion            -> %d (%u.%u)\n", (int)r, maj, min);

  nvJitLinkHandle handle = nullptr;
  const char *opts[] = {"-lto", "-arch=sm_80"};
  r = nvJitLinkCreate(&handle, 2, opts);
  printf("nvJitLinkCreate(-lto,arch)  -> %d\n", (int)r);

  /* 假 LTOIR 载荷（仅测 API 形态；桩语境下不会真正链接） */
  static const unsigned char payload[] = {0x42, 0x43, 0xC0, 0xDE};
  r = nvJitLinkAddData(handle, NVJITLINK_INPUT_LTOIR, payload, sizeof(payload),
                       "probe_fake.ltoir");
  printf("nvJitLinkAddData(LTOIR)     -> %d\n", (int)r);

  r = nvJitLinkComplete(handle);
  printf("nvJitLinkComplete           -> %d\n", (int)r);

  size_t csize = 0;
  r = nvJitLinkGetLinkedCubinSize(handle, &csize);
  printf("nvJitLinkGetLinkedCubinSize -> %d (size=%zu)\n", (int)r, csize);

  r = nvJitLinkDestroy(&handle);
  printf("nvJitLinkDestroy            -> %d\n", (int)r);

  /* 桩语义：任何真实 JIT-link 尝试应显式失败（ERROR_LIBRARY=-2），不静默假成功 */
  return 0;
}