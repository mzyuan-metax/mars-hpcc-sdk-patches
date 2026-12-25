#!/bin/bash
# preflight.sh —— 安装前置检查（驱动 /opt/htdriver + SDK /opt/hpcc）
# 约定：binary-package-install.md §3——缺失打印引导并中止，不得静默跳过。
set -u
FAIL=0

echo "== preflight: 驱动与 SDK =="

if [ -d /opt/htdriver ] && command -v ht-smi >/dev/null 2>&1; then
  echo "  [OK] 驱动在位（/opt/htdriver + ht-smi 可用）"
else
  echo "  [MISS] 驱动缺失——请先安装 mars-driver 包（/opt/htdriver + ht-smi）后重试"
  FAIL=1
fi

if [ -d /opt/hpcc ] && [ -x /opt/hpcc/bin/htcc ]; then
  echo "  [OK] SDK 在位（/opt/hpcc + htcc）"
else
  echo "  [MISS] SDK 缺失——请先安装 HTHPCC SDK（/opt/hpcc）后重试"
  FAIL=1
fi

if [ "$FAIL" -ne 0 ]; then
  echo "preflight 失败：先装驱动与 SDK（系统级组件，按官方流程），再运行本包"
  exit 1
fi
exit 0
