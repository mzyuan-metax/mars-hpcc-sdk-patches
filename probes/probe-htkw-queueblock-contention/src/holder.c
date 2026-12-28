/*
 * holder.c — 争用实验进程 A：持有活动 GPU 上下文
 *
 * vllm-mars issue #4 定界探针：进程 B 在退出期做运行时 teardown 时，
 * 若进程 A 的活动 GPU 上下文在位，htkwCreateQueueBlock type:21 ioctl
 * 超时重试（[HTKW][E]queues.c:844）。本程序扮演「活动上下文」一方。
 *
 * 用法:
 *   holder [--device N] [--hold-secs S] [--busy] [--alloc-mb M] [--quiet]
 *     --device N     设备序号（默认 0；用 HC_VISIBLE_DEVICES 控制可见性时恒为 0）
 *     --hold-secs S  持有时长（秒，默认 60；到点自行退出释放上下文）
 *     --busy         持有期间循环 H2D/D2H memcpy（保持队列/调度器活动）
 *     --alloc-mb M   分配显存大小（默认 256 MiB）
 *     --quiet        抑制周期心跳日志
 *
 * 退出方式：自然超时退出（正常 teardown 路径）或被 SIGTERM kill。
 * 输出：每行带 UTC 时间戳 + PID，供时间线对账。
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <signal.h>
#include <unistd.h>
#include "hc_runtime.h"

static volatile sig_atomic_t g_stop = 0;
static void on_term(int s) { (void)s; g_stop = 1; }

#define HC_CHECK(call)                                                     \
    do {                                                                   \
        hcError_t _e = (call);                                             \
        if (_e != hcSuccess) {                                             \
            fprintf(stderr, "[%s] holder: %s failed: %d (%s) pid=%d\n",    \
                    __func__, #call, (int)_e, hcGetErrorString(_e),        \
                    (int)getpid());                                        \
            exit(2);                                                       \
        }                                                                  \
    } while (0)

static void ts(void)
{
    struct timespec tp;
    clock_gettime(CLOCK_REALTIME, &tp);
    struct tm tm;
    gmtime_r(&tp.tv_sec, &tm);
    fprintf(stdout, "[%04d-%02d-%02d %02d:%02d:%02d.%03ldZ] holder pid=%d ",
            tm.tm_year + 1900, tm.tm_mon + 1, tm.tm_mday, tm.tm_hour,
            tm.tm_min, tm.tm_sec, tp.tv_nsec / 1000000, (int)getpid());
    fflush(stdout);
}

int main(int argc, char **argv)
{
    int dev = 0;
    int hold_secs = 60;
    int busy = 0;
    size_t alloc_mb = 256;
    int quiet = 0;

    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--device") && i + 1 < argc) dev = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--hold-secs") && i + 1 < argc) hold_secs = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--busy")) busy = 1;
        else if (!strcmp(argv[i], "--alloc-mb") && i + 1 < argc) alloc_mb = (size_t)atoi(argv[++i]);
        else if (!strcmp(argv[i], "--quiet")) quiet = 1;
        else { fprintf(stderr, "unknown arg: %s\n", argv[i]); return 1; }
    }

    signal(SIGTERM, on_term);
    signal(SIGINT, on_term);
    /* 行缓冲：就绪标记须对轮询方（run_matrix start_holder）实时可见 */
    setvbuf(stdout, NULL, _IOLBF, 0);

    ts(); printf("START device=%d hold=%ds busy=%d alloc=%zuMB\n",
                 dev, hold_secs, busy, alloc_mb);

    hcError_t rc = hcSetDevice(dev);
    if (rc != hcSuccess) {
        ts(); printf("hcSetDevice(%d) failed: %d (%s) — no device?\n",
                     dev, (int)rc, hcGetErrorString(rc));
        return 3;
    }

    hcCtx_t ctx = NULL;
    HC_CHECK(hcCtxCreate(&ctx, 0, (hcDevice_t)dev));
    ts(); printf("ctx created id-unknown\n");

    void *dptr = NULL;
    HC_CHECK(hcMalloc(&dptr, alloc_mb << 20));
    void *hptr = malloc(1 << 20);
    memset(hptr, 0x5a, 1 << 20);
    HC_CHECK(hcMemcpy(dptr, hptr, 1 << 20, hcMemcpyHostToDevice));
    HC_CHECK(hcCtxSynchronize());
    ts(); printf("alloc %zuMiB + initial memcpy done\n", alloc_mb);

    /* 持有阶段：忙等 memcpy 或静置持上下文 */
    long iter = 0;
    while (!g_stop) {
        /* 每秒检查一次停止标志（hold 到期或 SIGTERM） */
        struct timespec t0, t1;
        clock_gettime(CLOCK_REALTIME, &t0);
        for (int s = 0; s < hold_secs && !g_stop; s++) {
            struct timespec sl = {0, 200000000};
            nanosleep(&sl, NULL);
            if (busy) {
                HC_CHECK(hcMemcpy(dptr, hptr, 1 << 20, hcMemcpyHostToDevice));
                HC_CHECK(hcMemcpy(hptr, dptr, 1 << 20, hcMemcpyDeviceToHost));
                iter++;
            }
            clock_gettime(CLOCK_REALTIME, &t1);
            long elapsed = (long)(t1.tv_sec - t0.tv_sec);
            if (!quiet && (elapsed % 10 == 0) && elapsed > 0) {
                ts(); printf("holding elapsed=%lds busy_iters=%ld\n", elapsed, iter);
            }
        }
        break;
    }

    ts(); printf("STOP reason=%s busy_iters=%ld — releasing context\n",
                 g_stop ? "signal" : "timeout", iter);
    free(hptr);
    hcFree(dptr);
    hcCtxDestroy(ctx);
    hcCtxSynchronize();
    ts(); printf("EXIT clean\n");
    return 0;
}
