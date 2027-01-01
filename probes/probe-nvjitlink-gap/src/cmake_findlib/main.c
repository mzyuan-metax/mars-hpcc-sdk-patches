/* findlib_probe main.c — find_library 命中载体的最小编译运行面 */
#include <nvJitLink.h>
#include <stdio.h>

int main(void) {
  unsigned maj = 0, min = 0;
  nvJitLinkResult r = nvJitLinkVersion(&maj, &min);
  printf("findlib_probe: nvJitLinkVersion rc=%d %u.%u\n", (int)r, maj, min);
  return (r == NVJITLINK_SUCCESS) ? 0 : 1;
}