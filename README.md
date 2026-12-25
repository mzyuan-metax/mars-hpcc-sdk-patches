[中文版](README_CN.md)

# mars-hpcc-sdk-patches

# 1. Overview

Boundary-repair patch library for the Mars HTHPCC SDK: minimal-reproduction probes,
equivalent surgeries, and header-level compatibility patches for known gaps in SDK
components (htcc compiler, hcThrust, hcCUB, hcTriton, hc_runtime). The SDK ships as
binaries without source, so this repository never patches the SDK itself — it develops
**module support around the gap** (header overrides, staged template-library patches,
build-side gating) and keeps black-box boundary evidence.

Work happens on `main`; after real-card verification a patch set is frozen onto an
SDK-version branch (`sdk-<version>`) with a matching tag and Release. Vendor
platform-level updates (new SDK) trigger probe-suite re-runs — stale conclusions are
never carried over.

## Versions

| Branch | Status | Notes |
|---|---|---|
| `main` | 🔄 development | patch families flat; probes + recipes; version-cut from verified state |
| `sdk-<version>` | planned | cut after real-card verification; frozen; one per verified SDK version line |

# 2. Features

**Patch families (5, all real-card verified at intake):**

- `cccl-transform-reduce` — equivalent-surgery package for the hcCUB
  `DeviceReduce::TransformReduce` generational gap (nested transform iterator +
  `Reduce`; real-card e2e closed loop);
- `cccl-iota-diff` — staged CCCL one-line patch for the htcc `__int128` expression
  gap (`counting_iterator::difference_type` fallback);
- `mars-compat-headers` — include-path-first override headers aliasing the hc
  execution-policy backend to the NVIDIA namespace names (zero consumer changes);
- `rmm-cccl-decl-shim` — CCCL 3.6 declaration-level compat shim;
- `cuda-bindings-standin` — platform stand-in for `cuda.bindings` driver/runtime.

**Probes:** boundary-delineation probes with a regression gate — a gap disappearing
auto-alerts "convert to supported" (xfail tracking precedent).

**Recipes:** cross-version build-side workarounds (htcc visibility preset fix,
int128 three-layer workaround, bf16 `tl.sum` fp32 accumulation, FP8/FP4 honest
hardware gating).

**Not in scope (honest dead ends, gating only):** cuFile/GDS storage direct-read
(vendor kernel module, non-portable), FP8/FP4 hardware execution units (software
semantic paths only), hcFaiss SDK distribution channel (vendor package + our adapted
CPU-route version both exist; channel confirmation tracked separately).

# 3. Functionality

- Apply a patch family from a consuming project's build system (idempotent, marker
  guarded; the SDK install tree is never modified);
- Delineate a new gap: minimal reproduction → boundary matrix → real-card evidence →
  regression probe;
- Track gap status in [GAPS.md](GAPS.md) (four-state ledger: supported / unsupported
  with concrete cause / tentatively-unsupported / convert-to-supported), cross-linked
  with the platform skills' known-gap queues;
- Gap inventory at intake: 13 ledger items across three fixability classes —
  header-level fixable / self-maintained source-line fixable / dead-end gating.

# 4. Prompt

```text
Read GAPS.md and patches/README.md. Apply patch family <family> to the consuming
project's staged dependency tree, run its verification script on the real-card
machine, and record the result in the family README's verification section.
Respect the GPU release discipline (deploy → occupy → test → release).
```

Full conventions: [AGENTS.md](AGENTS.md).

# 5. Build

This repository ships no binaries; "build" = applying a patch family in a consuming
project:

```bash
# TransformReduce equivalent surgery (materialize a patched source tree)
./patches/cccl-transform-reduce/apply_surgery.sh <dependency-source-tree> <output-tree>

# staged CCCL int128 patch (idempotent, marker-guarded)
python3 patches/cccl-iota-diff/patch_cccl_iota_diff.py <staged-cccl-tree>/cuda/__fwd/iterator.h
```

Detailed steps per family: `patches/README.md`.

# 6. Verify

```bash
# real-card e2e for the surgery package (queue-aware runner scripts)
TREE=<output-tree> ./patches/cccl-transform-reduce/build_e2e.sh all
./patches/cccl-transform-reduce/run_e2e.sh all

# regression probe: gap-present check (auto-alerts on convert-to-supported)
python3 probes/probe-tltrans-store/diag_transpose_gap.py

# release discipline: ht-smi | tail -12  →  no process found
```

# 7. Run (Demo)

A consuming project wires `mars-compat-headers` first on the include path so the
NVIDIA-named execution policies resolve to the hc backend with zero source changes:

```bash
# example: dependency build with compat override first
export CPLUS_INCLUDE_PATH="$REPO/patches/mars-compat-headers:$CPLUS_INCLUDE_PATH"
# then build the consuming project normally (htcc toolchain)
```

# 8. Requirements

- **Hardware**: Mars GPU.
- **Software**: HTHPCC SDK ≥ 3.10.2.6; htcc toolchain on `PATH`; Python 3 for patch
  scripts.
- **Verification environment**: air-gapped real-card machine (GPU test-cycle
  discipline applies: deploy → occupy → test → release).

# 9. Releases

`main` is the development line; no release yet. After real-card verification a patch
set is frozen onto an `sdk-<version>` branch with a matching tag and release
(naming conventions in AGENTS.md §2).

# Disclaimer / 免责声明

本仓库代码基于上游开源项目适配修改，仅供研究测试使用。运行产生的任何系统异常、GPU 硬件损坏、数据丢失等风险，均由使用者自行承担，仓库维护者不承担相关责任。使用即表示同意本声明。联系邮箱：labelnet@foxmail.com。

The code in this repository is adapted from upstream open-source projects for research and testing only. Users shall bear all risks including system exceptions, GPU hardware damage, data loss, etc. The maintainers are not liable for any damages. By using this code, you agree to this disclaimer. Contact: labelnet@foxmail.com.
