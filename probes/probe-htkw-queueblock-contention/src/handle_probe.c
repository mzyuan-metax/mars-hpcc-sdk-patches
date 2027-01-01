/*
 * handle_probe.c — htkw 直连探索探针（type:21 队列块语义取证）
 *
 * 目的：绕开全部运行时/框架层，直接经公开 SDK 头 htkw/htkw.h 调
 * htkwCreateQueueBlock(HT_QUEUE_COMPUTE_MQL=21)，对照「无活动上下文」
 * 与「有活动上下文（holder 在位）」两种状态的返回码/耗时/日志，
 * 定界 type:21 创建超时是否为驱动接口层原生行为。
 *
 * 注意：htkwCreateQueueBlock 完整语义需要 ring buffer 等前置资源
 * （运行时经 htkwAllocRingBuff/htkwAllocateQueueInfo 准备）。本探针
 * 以最小参数直调（QueueAddress=NULL/QueueSize=0/Event=NULL），
 * 目的是观察接口层对「设备被占用」的响应形态（ETIMEDOUT 重试 vs
 * 参数错误即时返回），不保证创建成功——失败形态本身即定界证据。
 *
 * 用法:
 *   handle_probe [--type N] [--node N] [--attempts N]
 *     --type N     HT_QUEUE_TYPE（默认 21 = COMPUTE_MQL；对照 1/2/22）
 *     --node N     NodeId（默认 0）
 *     --attempts N 创建尝试次数（默认 3，间隔 1s）
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <dlfcn.h>
#include <stdint.h>
#include "htkw/htkw.h"

typedef HTKW_STATUS (*fn_open)(void);
typedef HTKW_STATUS (*fn_create_qb)(HTuint32, HT_QUEUE_TYPE, HTuint32,
                                    HT_QUEUE_PRIORITY, void *, HTuint64,
                                    HtEvent *, uint32_t, HtQueueResource *,
                                    const HTuint32 *);
typedef HTKW_STATUS (*fn_destroy_q)(HT_QUEUEID);
typedef HTKW_STATUS (*fn_query_q)(HTuint32, HT_QUEUE_TYPE);
typedef HTKW_STATUS (*fn_close)(void);

static double now_sec(void)
{
    struct timespec tp;
    clock_gettime(CLOCK_MONOTONIC, &tp);
    return tp.tv_sec + tp.tv_nsec * 1e-9;
}

int main(int argc, char **argv)
{
    int type = 21;
    HTuint32 node = 0;
    int attempts = 3;

    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--type") && i + 1 < argc) type = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--node") && i + 1 < argc) node = (HTuint32)atoi(argv[++i]);
        else if (!strcmp(argv[i], "--attempts") && i + 1 < argc) attempts = atoi(argv[++i]);
        else { fprintf(stderr, "unknown arg: %s\n", argv[i]); return 1; }
    }

    void *h = dlopen("libhtkw.so.1", RTLD_NOW | RTLD_LOCAL);
    if (!h) { fprintf(stderr, "dlopen libhtkw.so.1: %s\n", dlerror()); return 2; }
    fn_open f_open = (fn_open)dlsym(h, "htkwOpenHTCD");
    fn_create_qb f_create = (fn_create_qb)dlsym(h, "htkwCreateQueueBlock");
    fn_destroy_q f_destroy = (fn_destroy_q)dlsym(h, "htkwDestroyQueue");
    fn_query_q f_query = (fn_query_q)dlsym(h, "htkwQueryQueue");
    fn_close f_close = (fn_close)dlsym(h, "htkwCloseHTCD");
    if (!f_open || !f_create) {
        fprintf(stderr, "dlsym failed: open=%p create=%p\n", (void*)f_open, (void*)f_create);
        return 2;
    }
    printf("handle_probe pid=%d type=%d node=%u attempts=%d\n",
           getpid(), type, node, attempts);
    printf("symbols: open=%p createQueueBlock=%p destroy=%p query=%p close=%p\n",
           (void*)f_open, (void*)f_create, (void*)f_destroy, (void*)f_query, (void*)f_close);
    fflush(stdout);

    HTKW_STATUS st = f_open();
    printf("htkwOpenHTCD -> %d\n", (int)st);
    fflush(stdout);
    if (st != 0) return 3;

    if (f_query) {
        double t0 = now_sec();
        HTKW_STATUS qs = f_query(node, (HT_QUEUE_TYPE)type);
        printf("htkwQueryQueue(node=%u,type=%d) -> %d (%.3fs)\n",
               node, type, (int)qs, now_sec() - t0);
        fflush(stdout);
    }

    HtQueueResource res;
    memset(&res, 0, sizeof(res));
    for (int i = 0; i < attempts; i++) {
        double t0 = now_sec();
        /* 最小参数直调：无 ring buffer 前置（观察接口层响应形态） */
        HTKW_STATUS s = f_create(node, (HT_QUEUE_TYPE)type, 100,
                                 HT_QUEUE_PRIORITY_NORMAL, NULL, 0,
                                 NULL, 0, &res, NULL);
        double dt = now_sec() - t0;
        printf("attempt %d: htkwCreateQueueBlock(type=%d) -> %d (%.3fs)\n",
               i, type, (int)s, dt);
        fflush(stdout);
        if (s == 0 && f_destroy) {
            /* 若成功，尽力释放（QueueId 语义未知，跳过 destroy 保守处理） */
            printf("  (created — leaving resource; probe is single-shot)\n");
            break;
        }
        sleep(1);
    }

    if (f_close) f_close();
    printf("handle_probe done\n");
    return 0;
}
