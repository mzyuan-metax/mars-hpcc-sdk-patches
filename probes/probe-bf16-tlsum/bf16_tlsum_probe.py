#!/usr/bin/env python3
"""bf16_tlsum_probe.py —— hcTriton bf16 tile 级 tl.sum 缺口最小探针

缺口背景（GAPS.md #2）：hcTriton mars 后端对 bf16 tile 的 tl.sum 存在 lowering
缺口（MLIR→LLIR `unrealized_conversion_cast i16→bf16` 失败）；fp16 同构正常。
来源：flash-prefill-mars 真机实证。

判据：bf16 kernel 编译/运行失败而 fp16 正常 = 缺口复现；
     bf16 亦通过 = 缺口消失（转支持候选，更新 GAPS #2）。
规避对照：bf16 → fp32 累加（tl.sum(x.to(tl.float32))）应恒通过。
"""
import sys
import torch
import triton
import triton.language as tl


@triton.jit
def sum_kernel(x_ptr, out_ptr, N: tl.constexpr):
    offs = tl.arange(0, N)
    x = tl.load(x_ptr + offs)
    s = tl.sum(x, axis=0)          # tile 级 tl.sum（dtype 由入参决定）
    tl.store(out_ptr, s)


@triton.jit
def sum_kernel_fp32acc(x_ptr, out_ptr, N: tl.constexpr):
    offs = tl.arange(0, N)
    x = tl.load(x_ptr + offs)
    s = tl.sum(x.to(tl.float32), axis=0)   # 规避形态：fp32 累加
    tl.store(out_ptr, s.to(x.dtype))


def run_case(name, dtype):
    N = 64
    x = torch.randn(N, dtype=dtype, device="cuda")
    out = torch.zeros(1, dtype=dtype, device="cuda")
    try:
        sum_kernel[(1,)](x, out, N=N)
        torch.cuda.synchronize()
        ref = x.float().sum()
        ok = torch.allclose(out.float(), ref.reshape(1), rtol=1e-2, atol=1e-2)
        print(f"  [RUN-OK]    {name}: tl.sum 编译+运行通过，数值 {'对' if ok else '偏'}")
        return True
    except Exception as e:
        import os, traceback
        msg = str(e).splitlines()[0][:100] if str(e) else repr(e)
        print(f"  [FAIL]      {name}: {msg}")
        if os.environ.get("PROBE_DEBUG"):
            traceback.print_exc()
        return False


def run_fp32acc_case(name, dtype):
    N = 64
    x = torch.randn(N, dtype=dtype, device="cuda")
    out = torch.zeros(1, dtype=dtype, device="cuda")
    try:
        sum_kernel_fp32acc[(1,)](x, out, N=N)
        torch.cuda.synchronize()
        print(f"  [RUN-OK]    {name} (fp32 累加规避): 通过")
        return True
    except Exception as e:
        msg = str(e).splitlines()[0][:100] if str(e) else repr(e)
        print(f"  [FAIL]      {name} (fp32 累加规避): {msg}")
        return False


def main():
    print("=== hcTriton bf16 tile tl.sum 缺口探针 ===")
    print(f"triton={triton.__version__}  torch={torch.__version__}")
    print("--- 直接 tl.sum（缺口候选）---")
    fp16_ok = run_case("fp16", torch.float16)
    bf16_ok = run_case("bf16", torch.bfloat16)
    print("--- fp32 累加规避对照 ---")
    bf16_acc_ok = run_fp32acc_case("bf16", torch.bfloat16)
    print("--- 判读 ---")
    if not bf16_ok and fp16_ok:
        print("缺口复现：bf16 tl.sum 失败而 fp16 正常（GAPS #2 成立）")
    elif bf16_ok:
        print("缺口消失：bf16 tl.sum 通过（转支持候选——更新 GAPS #2 + dev-frameworks 队列）")
    else:
        print("双失败或双过——需人工判读（见上方明细）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
