# probe-bf16-tlsum —— hcTriton bf16 tile 级 `tl.sum` 缺口探针

**对应缺口**：GAPS.md #2——hcTriton mars 后端 bf16 tile `tl.sum` lowering 缺口
（MLIR→LLIR `unrealized_conversion_cast i16→bf16` 失败；fp16 同构正常）。
来源：flash-prefill-mars 真机实证。

## 运行（真机，fa-venv 含 hcTriton）

```bash
/home/test/fa-venv/bin/python bf16_tlsum_probe.py
```

## 判据

- bf16 失败而 fp16 正常 → 缺口复现（GAPS #2 成立）；
- bf16 亦通过 → 缺口消失（转支持候选——更新 GAPS #2 + dev-frameworks 队列）；
- fp32 累加规避对照应恒通过（规避有效性验证）。

## 版本口径

结论绑定验证时 SDK 版本；厂商平台级更新（新 SDK）后重跑再下结论。

## 真机取证（2026-12-25，fa-venv hcTriton 3.6.0 + torch hpcc，GPU 空闲态）

| 用例 | 结果 |
|---|---|
| fp16 直接 `tl.sum` | **RUN-OK**（编译+运行+数值对） |
| bf16 直接 `tl.sum` | **FAIL**——`Internal Triton translate mlir to llir error`（MLIR→LLIR lowering 缺口） |
| bf16 + fp32 累加规避（`tl.sum(x.to(tl.float32))`） | **RUN-OK**（规避有效） |

**结论**：**缺口复现**——bf16 tile `tl.sum` 败于 MLIR→LLIR 翻译而 fp16 正常，fp32 累加
规避有效（GAPS #2 成立）。与 int128/tuple/visibility 探针不同，**本缺口最小复现即触发**
（hcTriton codegen 层缺口，非库上下文依赖）。

**运行前提**：`HPCC_PATH=/opt/hpcc` 须先于 import（hcTriton mars 后端经 `hpcc_path` 定位
SDK include——缺失则 `hdrhpcc_dirs()` 报 `NoneType`）；`HOME`/`TRITON_CACHE_DIR` 须可写。

**回归门禁**：本探针可作 GAPS #2 回归门禁——bf16 格若未来转 RUN-OK → 缺口消失告警
「转支持」（更新 GAPS #2 + dev-frameworks 队列 + flash-prefill 技能）。

