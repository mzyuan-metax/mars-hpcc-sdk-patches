#!/usr/bin/env python3
"""
torch-holder.py — torch 级活动上下文持有者（计算活动争用轴）

矩阵 C 级全格 CLEAN 后（最小/50GB/忙碌 DMA holder 均不阻塞 teardown），
剩余争用轴 = 对端**计算内核活动**（sglang/vllm serve 足迹特征）。
本脚本以 torch 持续 matmul 保持计算活动 + 可选大显存预留，
作为进程 A（holder）；进程 B（churn C 客户端 / torch 客户端）观测
type:21 重试与退出期挂起。

用法: torch-holder.py [hold_secs] [alloc_mb] [device]
就绪标记（轮询判据）: "torch-holder pid=... ready"
"""
import os
import sys
import time

hold = int(sys.argv[1]) if len(sys.argv) > 1 else 120
alloc_mb = int(sys.argv[2]) if len(sys.argv) > 2 else 0
dev = sys.argv[3] if len(sys.argv) > 3 else "0"

import torch  # noqa: E402

torch.cuda.set_device(int(dev))
keep = None
if alloc_mb > 0:
    # fp16 大缓冲预留（2 字节/元素）
    keep = torch.empty(alloc_mb * 1024 * 1024 // 2, dtype=torch.float16,
                       device=f"cuda:{dev}")
    torch.cuda.synchronize()

print(f"torch-holder pid={os.getpid()} ready hold={hold}s alloc={alloc_mb}MB dev={dev}",
      flush=True)

t0 = time.time()
x = torch.randn(4096, 4096, device=f"cuda:{dev}", dtype=torch.float16)
y = torch.randn(4096, 4096, device=f"cuda:{dev}", dtype=torch.float16)
iters = 0
while time.time() - t0 < hold:
    z = x @ y            # 持续计算活动（CE/compute 队列在位）
    x = z / (z.norm() + 1e-6)   # 防溢出归一
    iters += 1
    if iters % 50 == 0:
        torch.cuda.synchronize()
torch.cuda.synchronize()
print(f"torch-holder done iters={iters} elapsed={time.time()-t0:.1f}s", flush=True)
