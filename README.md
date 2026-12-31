# mars-hpcc-sdk-patches

[中文版](README_CN.md)

## 1. Overview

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

### Versions

sdk-patches carries its **own version number** (`0.x.0`, the `VERSION` file) independent
of the SDK. Each release pairs a patch version with an SDK version; the `.run` name
encodes both (`mars-hpcc-sdk-patches-0.x.0-hpcc<SDK>-x86_64.run`).

| Reference | Type | Notes |
|---|---|---|
| `main` | development line | patch families flat; probes + recipes |
| `sdk-<version>` | SDK integration line | one per verified SDK line; receives merged releases (current: `sdk-3.10.2.6`) |
| `v0.x.0` | release tag | each tested patch set; the consumer-facing reference (current: `v0.3.0`) |

## 2. Features

**Patch families (6, all real-card verified at intake):**

- `cccl-transform-reduce` — equivalent-surgery package for the hcCUB
  `DeviceReduce::TransformReduce` generational gap (nested transform iterator +
  `Reduce`; real-card e2e closed loop);
- `cccl-iota-diff` — staged CCCL one-line patch for the htcc `__int128` expression
  gap (`counting_iterator::difference_type` fallback);
- `mars-compat-headers` — include-path-first override headers aliasing the hc
  execution-policy backend to the NVIDIA namespace names (zero consumer changes),
  plus the `<cuda/cmath>` libcu++ umbrella header forwarding to the SDK's htcc-compatible
  `<cuda/std/cmath>` and supplying `cuda::ceil_div` (GAPS #14);
- `rmm-cccl-decl-shim` — CCCL 3.6 declaration-level compat shim;
- `cuda-bindings-standin` — platform stand-in for `cuda.bindings` driver/runtime;
- `nvjitlink-shim` — PTX/cubin JIT-link shim for the missing libnvJitLink (GAPS
  #24): static symbol mapping + install wiring with marker-guarded idempotent
  apply + unified declaration-surface stub headers + consumer guide; real-card
  e2e PASS ×2 (LTOIR input path stays an honest dead end, gated).

**Probes:** boundary-delineation probes with a regression gate — a gap disappearing
auto-alerts "convert to supported" (xfail tracking precedent).

**Recipes (8):** cross-version build-side workarounds — htcc visibility preset fix,
int128 three-layer workaround, bf16 `tl.sum` fp32 accumulation, FP8/FP4 honest hardware
gating, PTX→ROCm C++ substitution strategy, the `__grid_constant__` empty-macro
keyword workaround (GAPS #15), warp-64 cooperative_groups shuffle rewrite (GAPS
#23), and htkw queue-block teardown-contention gating (GAPS #25/#26).

**Distribution:** every verified patch set is packaged as a self-extracting `.run`
installer that lays files out under **`/opt/hpcc-patches`** and wires the environment
through `/etc/profile.d/hpcc-patches.sh` (see §5).

**Not in scope (honest dead ends, gating only):** cuFile/GDS storage direct-read
(vendor kernel module, non-portable), FP8/FP4 hardware execution units (software
semantic paths only), hcFaiss SDK distribution channel (vendor package + our adapted
CPU-route version both exist; channel confirmation tracked separately).

## 3. Functionality

- Apply a patch family from a consuming project's build system (idempotent, marker
  guarded; the SDK install tree is never modified);
- Delineate a new gap: minimal reproduction → boundary matrix → real-card evidence →
  regression probe;
- Track gap status in [GAPS.md](GAPS.md) (four-state ledger: supported / unsupported
  with concrete cause / tentatively-unsupported / convert-to-supported), cross-linked
  with the platform skills' known-gap queues;
- Gap ledger: 26 items across three fixability classes — header-level fixable /
  self-maintained source-line fixable / dead-end gating (see [GAPS.md](GAPS.md)).

## 4. Prompt

```text
Read GAPS.md and patches/README.md. Apply patch family <family> to the consuming
project's staged dependency tree, run its verification script on the real-card
machine, and record the result in the family README's verification section.
Respect the GPU release discipline (deploy → occupy → test → release).
```

Full conventions: [AGENTS.md](AGENTS.md).

## 5. Build & Install

This repository ships no binaries in-tree; artifacts are produced by packaging and
applied either per-family or via the installer.

**Apply a single patch family** (idempotent, marker-guarded; the SDK install tree is
never modified):

```bash
# TransformReduce equivalent surgery (materialize a patched source tree)
./patches/cccl-transform-reduce/apply_surgery.sh <dependency-source-tree> <output-tree>

# staged CCCL int128 patch (idempotent, marker-guarded)
python3 patches/cccl-iota-diff/patch_cccl_iota_diff.py <staged-cccl-tree>/cuda/__fwd/iterator.h
```

Detailed steps per family: `patches/README.md`.

**Package the `.run` installer** (from a verified `sdk-<version>` branch; `VERSION`
and `SDK_VERSION` are fail-fast inputs — placeholder tokens are rejected):

```bash
SDK_VERSION=<SDK_VERSION> bash scripts/pack.sh
# → dist/mars-hpcc-sdk-patches-<VERSION>-hpcc<SDK_VERSION>-x86_64.run  (+ .sha256)
```

**Install / uninstall** (installs to `/opt/hpcc-patches`; the environment is wired
through a managed marker block in `/etc/profile.d/hpcc-patches.sh` — `~/.bashrc` is
never touched; uninstall is manifest-driven and leaves no residue):

```bash
sudo bash mars-hpcc-sdk-patches-<VERSION>-hpcc<SDK_VERSION>-x86_64.run   # install
source /etc/profile.d/hpcc-patches.sh                                    # activate env
sudo /opt/hpcc-patches/uninstall.sh                                      # clean uninstall
```

The installer's `env.sh` exports `HPCC_PATCHES_HOME=/opt/hpcc-patches` and prepends
`$HPCC_PATCHES_HOME/include` to `CPLUS_INCLUDE_PATH`/`CPATH` and
`$HPCC_PATCHES_HOME/standin` to `PYTHONPATH`, so consuming projects pick up the
compat headers and stand-ins with zero source changes.

### Directory structure

Repository layout (source of truth; `dist/` holds packaged artifacts, not tracked):

```text
mars-hpcc-sdk-patches/
├── patches/            # patch families (one dir per family, each with README.md)
│   ├── cccl-iota-diff/         # staged CCCL __int128 patch (GAPS #7)
│   ├── cccl-transform-reduce/  # hcCUB TransformReduce equivalent surgery (GAPS #10)
│   ├── cuda-bindings-standin/  # cuda.bindings platform stand-in
│   ├── nvjitlink-shim/         # PTX/cubin JIT-link shim (GAPS #24)
│   ├── mars-compat-headers/    # hc execution-policy aliases + <cuda/cmath> (GAPS #14)
│   └── rmm-cccl-decl-shim/     # CCCL 3.6 declaration shim
├── recipes/            # cross-version build-side workarounds (markdown, no code)
├── probes/             # boundary-delineation probes + regression gate
├── include/            # install-state compat headers (mirrored to /opt/hpcc-patches/include)
├── standin/            # install-state platform stand-ins (→ PYTHONPATH)
├── scripts/
│   ├── pack.sh         # .run packager (VERSION + SDK_VERSION fail-fast)
│   └── templates/      # install.sh / uninstall.sh / preflight.sh / env.sh
├── GAPS.md             # four-state gap ledger (cross-linked with platform skills)
├── AGENTS.md           # maintenance conventions
└── VERSION             # patch package version (e.g. 0.3.0)
```

Install-state layout under `/opt/hpcc-patches` (payload + installer-generated files):

```text
/opt/hpcc-patches/
├── include/            # compat headers  (→ CPLUS_INCLUDE_PATH / CPATH)
├── standin/            # platform stand-ins (→ PYTHONPATH)
├── patches/  recipes/  probes/   # source assets (for per-family apply / reference)
├── install-manifest.txt          # generated; uninstall is driven by this
├── uninstall.sh  preflight.sh  env.sh
└── ...
```

## 6. Verify

```bash
# real-card e2e for the surgery package (queue-aware runner scripts)
TREE=<output-tree> ./patches/cccl-transform-reduce/build_e2e.sh all
./patches/cccl-transform-reduce/run_e2e.sh all

# regression probe: gap-present check (auto-alerts on convert-to-supported)
python3 probes/probe-tltrans-store/diag_transpose_gap.py

# release discipline: ht-smi | tail -12  →  no process found
```

## 7. Run (Demo)

A consuming project wires `mars-compat-headers` first on the include path so the
NVIDIA-named execution policies resolve to the hc backend with zero source changes:

```bash
# example: dependency build with compat override first
export CPLUS_INCLUDE_PATH="$REPO/patches/mars-compat-headers:$CPLUS_INCLUDE_PATH"
# then build the consuming project normally (htcc toolchain)
```

## 8. Requirements

- **Hardware**: Mars GPU.
- **Software**: HTHPCC SDK ≥ 3.10.2.6; htcc toolchain on `PATH`; Python 3 for patch
  scripts.
- **Verification environment**: air-gapped real-card machine (GPU test-cycle
  discipline applies: deploy → occupy → test → release).

## 9. Releases

Releases are **incremental**: a tested patch set bumps `VERSION`, packages a `.run`, and
is tagged `v0.x.0` (the consumer-facing reference). Each release merges into the current
`sdk-<version>` branch and `main`. Consumers reference a patch version directly
("install hpcc-sdk-patches 0.x.0") without waiting for an SDK branch to complete.

| Tag | Package | SDK | Assets |
|---|---|---|---|
| `v0.2.0` | 0.2.0 | 3.10.2.6 | `mars-hpcc-sdk-patches-0.2.0-hpcc3.10.2.6-x86_64.run` + `.sha256` (GitHub + Gitee) |
| `v0.3.0` | 0.3.0 | 3.10.2.6 | `mars-hpcc-sdk-patches-0.3.0-hpcc3.10.2.6-x86_64.run` + `.sha256` (GitHub + Gitee) |

## Disclaimer / 免责声明

本仓库代码基于上游开源项目适配修改，仅供研究测试使用。运行产生的任何系统异常、GPU 硬件损坏、数据丢失等风险，均由使用者自行承担，仓库维护者不承担相关责任。使用即表示同意本声明。联系邮箱：labelnet@foxmail.com。

The code in this repository is adapted from upstream open-source projects for research and testing only. Users shall bear all risks including system exceptions, GPU hardware damage, data loss, etc. The maintainers are not liable for any damages. By using this code, you agree to this disclaimer. Contact: labelnet@foxmail.com.
