/*
 * hctlassex_no_device.cpp — 附带缺陷最小复现：无可见设备时
 * hctlassExHandleCreate 段错误（应优雅失败）。
 *
 * 来源：vllm-mars issue #4 证据包 bench-nogpu-segfault.log——
 *   [HCTLASSEX][E]utils.cpp:10 get device failed, ret=no HPCC-capable device is detected
 *   !!!!!!! Segfault encountered !!!!!!!  in hctlassExHandleCreate
 * （pybind 构造路径；本探针走同一 C API 入口 hctlassExHandleCreate，
 *  其内部构造 ModuleManager——nm 实证 ModuleManager::ModuleManager()
 *  与 hctlassExHandleCreate 同库相邻符号）。
 *
 * 预期（缺陷态）：HC_VISIBLE_DEVICES="" 下调用 → SIGSEGV。
 * 预期（修复态）：返回 HCTLASS_EX_STATUS_* 错误码，进程干净退出。
 *
 * 用法:
 *   hctlassex_no_device [--visible]   # --visible = 对照组（设备可见，应成功或优雅报错）
 */
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdint>
#include <unistd.h>
/* hctlassEx.h 非自足头（缺 <cstdint>/hcStream_t 声明——附带观察点）：
 * 先引 runtime 伞头补齐基础类型，再引 hctlassEx.h */
#include "hc_runtime.h"
#include "hctlassEx/hctlassEx.h"

int main(int argc, char **argv)
{
    int visible = 0;
    for (int i = 1; i < argc; i++)
        if (!strcmp(argv[i], "--visible")) visible = 1;

    const char *vis = getenv("HC_VISIBLE_DEVICES");
    printf("hctlassex_no_device pid=%d visible_mode=%d HC_VISIBLE_DEVICES=%s\n",
           (int)getpid(), visible, vis ? vis : "(unset)");
    fflush(stdout);

    hctlassExHandle_t handle = nullptr;
    printf("calling hctlassExHandleCreate...\n");
    fflush(stdout);
    hctlassExStatus st = hctlassExHandleCreate(&handle);
    printf("hctlassExHandleCreate -> status=%d handle=%p\n", (int)st, (void*)handle);
    fflush(stdout);

    if (st == HCTLASS_EX_STATUS_SUCCESS && handle) {
        hctlassExHandleDestroy(handle);
        printf("handle destroyed\n");
    }
    printf("EXIT clean (no segfault)\n");
    return 0;
}
