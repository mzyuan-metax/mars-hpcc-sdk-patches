# probe-tltrans-store —— hcTriton `tl.trans` 独立 store 缺口诊断探针

**对应缺口**：GAPS.md #3——上游规范 kernel（transpose 模式，`tl.trans(b)` 直接 store）
在 mars 后端结果错乱；`tl.dot(a, tl.trans(b))` 操作数路径正常。flagtree/triton-mars
双安装交叉实证为后端血统级缺口（非下游合并回归）。

**来源**：flagtree-mars KI-FT-01（2026-12-24 定界）；项目内 xfail 跟踪 + 本诊断脚本固化。

**运行**（真机，需 hcTriton 环境）：

```bash
python3 diag_transpose_gap.py   # transpose kernel 单测：tl.trans 独立 store vs 操作数路径对照
```

**判读**：
- 独立 store 路径错乱 / 操作数路径正常 → 缺口仍在（维持 xfail）；
- 两路径均正确 → **缺口消失，自动告警「转支持」**——同步更新 GAPS.md #3、
  平台技能 dev-frameworks 缺口节、项目 `PORT-HISTORY.md`「转支持记录」，撤销 xfail。

**版本口径**：结论绑定验证时 SDK 版本；厂商平台级更新（新 SDK）后重跑再下结论。
