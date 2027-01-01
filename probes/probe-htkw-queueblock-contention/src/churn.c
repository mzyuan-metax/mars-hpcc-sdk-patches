/*
 * churn.c — 争用实验进程 B：上下文/流/内存操作与退出期 teardown 模拟
 *
 * vllm-mars issue #4 定界探针：在进程 A（holder）活动 GPU 上下文在位时，
 * 进程 B 执行各类 GPU 资源操作，观察 htkwCreateQueueBlock type:21 ioctl
 * 超时重试与退出期无超时挂起；并做「退出路径 vs 显式销毁路径」对照。
 *
 * 用法:
 *   churn --op OP [--device N] [--iters N] [--work-mb M] [--tag TAG]
 *
 * OP 取值（边界矩阵单元）:
 *   ctx          循环 hcCtxCreate/hcCtxDestroy（上下文创建销毁争用）
 *   stream       循环 hcStreamCreate/hcStreamDestroy
 *   mem          循环 hcMalloc/hcFree
 *   memcpy       hcMalloc + 循环 H2D/D2H memcpy + 周期 sync
 *   sync         循环 hcDeviceSynchronize（空转同步）
 *   exit         模拟 vllm bench 客户端退出路径：init + ctx + alloc +
 *                stream + 一次小 memcpy/sync 后【自然 return】——
 *                挂起若复现应发生在解释器/运行时 teardown 期
 *   hard         同 exit 但工作量完成后直接 _exit(0)（绕过运行时 teardown）
 *                ——「进程退出策略」缓解验证格
 *   teardown     同 exit 但【显式】hcCtxDestroy 后再 return——
 *                对照「非退出路径可否复用/规避」
 *   reset        同 exit 但显式 hcCtxDestroy + hcDeviceReset 后 return
 *
 * 输出：每操作一行 UTC 时间戳；--tag 标注矩阵单元。
 * 退出码：0 正常；2 API 错误；挂起时由外部 timeout 强杀（rc=124）。
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdarg.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include "hc_runtime.h"

static const char *g_tag = "-";

static void ts(const char *fmt, ...)
{
    struct timespec tp;
    clock_gettime(CLOCK_REALTIME, &tp);
    struct tm tm;
    gmtime_r(&tp.tv_sec, &tm);
    fprintf(stdout, "[%04d-%02d-%02d %02d:%02d:%02d.%03ldZ] churn pid=%d tag=%s ",
            tm.tm_year + 1900, tm.tm_mon + 1, tm.tm_mday, tm.tm_hour,
            tm.tm_min, tm.tm_sec, tp.tv_nsec / 1000000, (int)getpid(), g_tag);
    va_list ap;
    va_start(ap, fmt);
    vfprintf(stdout, fmt, ap);
    va_end(ap);
    fflush(stdout);
}

#define HC_CHECK(call)                                                     \
    do {                                                                   \
        hcError_t _e = (call);                                             \
        if (_e != hcSuccess) {                                             \
            ts("%s FAILED: %d (%s)\n", #call, (int)_e, hcGetErrorString(_e)); \
            exit(2);                                                       \
        }                                                                  \
    } while (0)

static double now_sec(void)
{
    struct timespec tp;
    clock_gettime(CLOCK_MONOTONIC, &tp);
    return tp.tv_sec + tp.tv_nsec * 1e-9;
}

int main(int argc, char **argv)
{
    const char *op = NULL;
    int dev = 0;
    int iters = 20;
    size_t work_mb = 64;

    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--op") && i + 1 < argc) op = argv[++i];
        else if (!strcmp(argv[i], "--device") && i + 1 < argc) dev = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--iters") && i + 1 < argc) iters = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--work-mb") && i + 1 < argc) work_mb = (size_t)atoi(argv[++i]);
        else if (!strcmp(argv[i], "--tag") && i + 1 < argc) g_tag = argv[++i];
        else { fprintf(stderr, "unknown arg: %s\n", argv[i]); return 1; }
    }
    if (!op) { fprintf(stderr, "need --op\n"); return 1; }

    if (hcSetDevice(dev) != hcSuccess) {
        ts("hcSetDevice(%d) FAILED — no visible device?\n", dev);
        return 3;
    }

    double t_start = now_sec();
    ts("OP=%s iters=%d work=%zuMB begin\n", op, iters, work_mb);

    hcCtx_t ctx = NULL;
    void *dptr = NULL;
    void *hptr = NULL;
    hcStream_t stream = NULL;
    int have_ctx = 0, have_mem = 0;

    if (!strcmp(op, "ctx")) {
        for (int i = 0; i < iters; i++) {
            double t0 = now_sec();
            HC_CHECK(hcCtxCreate(&ctx, 0, (hcDevice_t)dev));
            HC_CHECK(hcCtxDestroy(ctx));
            ctx = NULL;
            ts("iter %d ctx create+destroy %.3fs\n", i, now_sec() - t0);
        }
    } else if (!strcmp(op, "stream")) {
        HC_CHECK(hcCtxCreate(&ctx, 0, (hcDevice_t)dev)); have_ctx = 1;
        for (int i = 0; i < iters; i++) {
            double t0 = now_sec();
            HC_CHECK(hcStreamCreate(&stream));
            HC_CHECK(hcStreamDestroy(stream));
            stream = NULL;
            ts("iter %d stream create+destroy %.3fs\n", i, now_sec() - t0);
        }
    } else if (!strcmp(op, "mem")) {
        HC_CHECK(hcCtxCreate(&ctx, 0, (hcDevice_t)dev)); have_ctx = 1;
        for (int i = 0; i < iters; i++) {
            double t0 = now_sec();
            HC_CHECK(hcMalloc(&dptr, work_mb << 20));
            HC_CHECK(hcFree(dptr));
            dptr = NULL;
            ts("iter %d malloc+free %zuMiB %.3fs\n", i, work_mb, now_sec() - t0);
        }
    } else if (!strcmp(op, "memcpy")) {
        HC_CHECK(hcCtxCreate(&ctx, 0, (hcDevice_t)dev)); have_ctx = 1;
        HC_CHECK(hcMalloc(&dptr, work_mb << 20)); have_mem = 1;
        hptr = malloc(1 << 20);
        memset(hptr, 0xa5, 1 << 20);
        for (int i = 0; i < iters; i++) {
            double t0 = now_sec();
            HC_CHECK(hcMemcpy(dptr, hptr, 1 << 20, hcMemcpyHostToDevice));
            HC_CHECK(hcMemcpy(hptr, dptr, 1 << 20, hcMemcpyDeviceToHost));
            HC_CHECK(hcCtxSynchronize());
            ts("iter %d memcpy 1MiB x2 + sync %.3fs\n", i, now_sec() - t0);
        }
        free(hptr);
    } else if (!strcmp(op, "sync")) {
        HC_CHECK(hcCtxCreate(&ctx, 0, (hcDevice_t)dev)); have_ctx = 1;
        for (int i = 0; i < iters; i++) {
            double t0 = now_sec();
            HC_CHECK(hcDeviceSynchronize());
            ts("iter %d deviceSynchronize %.3fs\n", i, now_sec() - t0);
        }
    } else if (!strcmp(op, "exit") || !strcmp(op, "teardown") || !strcmp(op, "reset") || !strcmp(op, "hard")) {
        /* 模拟客户端：ctx + alloc + stream + 小工作量，然后走各自退出路径 */
        HC_CHECK(hcCtxCreate(&ctx, 0, (hcDevice_t)dev)); have_ctx = 1;
        HC_CHECK(hcMalloc(&dptr, work_mb << 20)); have_mem = 1;
        hptr = malloc(1 << 20);
        memset(hptr, 0x3c, 1 << 20);
        HC_CHECK(hcStreamCreate(&stream));
        HC_CHECK(hcMemcpyAsync(dptr, hptr, 1 << 20, hcMemcpyHostToDevice, stream));
        HC_CHECK(hcStreamSynchronize(stream));
        free(hptr); hptr = NULL;
        ts("workload done (ctx+alloc+stream+memcpy) — entering %s path\n", op);

        if (!strcmp(op, "hard")) {
            /* 缓解验证格：硬退出绕过运行时/解释器 teardown（atexit/析构链）——
             * 若争用下 exit 挂起而 hard 干净退出，则「进程退出策略」缓解成立 */
            HC_CHECK(hcCtxSynchronize());
            ts("hard exit: _exit(0) bypassing runtime teardown\n");
            fflush(stdout);
            _exit(0);
        }
        if (!strcmp(op, "teardown") || !strcmp(op, "reset")) {
            double t0 = now_sec();
            HC_CHECK(hcStreamDestroy(stream)); stream = NULL;
            HC_CHECK(hcFree(dptr)); dptr = NULL;
            HC_CHECK(hcCtxSynchronize());
            HC_CHECK(hcCtxDestroy(ctx)); ctx = NULL;
            if (!strcmp(op, "reset")) HC_CHECK(hcDeviceReset());
            ts("explicit destroy done %.3fs — now natural exit\n", now_sec() - t0);
        }
        /* 自然退出：return 后运行时/解释器 teardown（挂起观测点） */
        ts("returning from main — natural teardown begins\n");
        fflush(stdout);
        return 0;
        /* 若此处进程不退出（type:21 重试 / 无超时等待），即复现 issue #4 */
    } else {
        fprintf(stderr, "unknown op: %s\n", op);
        return 1;
    }

    /* 清理 */
    if (stream) hcStreamDestroy(stream);
    if (have_mem && dptr) hcFree(dptr);
    if (have_ctx && ctx) { hcCtxDestroy(ctx); }
    ts("OP=%s done total=%.3fs — natural exit\n", op, now_sec() - t_start);
    return 0;
}
