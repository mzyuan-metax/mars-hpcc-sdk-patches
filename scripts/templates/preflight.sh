#!/bin/bash
# preflight.sh —— 安装前置检查（驱动 + SDK）
# 约定：binary-package-install.md §3——缺失打印引导并中止，不得静默跳过。
#
# 实现注意（真机实证，2026-12-25）：
#   1) SDK 探测用 `find` 自遍历，**不用** shell 变量拼接路径再 `[ -x ]`——
#      部分共享真机上变量拼接路径的访问测试确定性失败（环境异常），find
#      自行遍历路径不受影响；`-L` 跟随符号链接（/opt/hpcc → /opt/hpcc-x.y.z）。
#   2) echo 内变量一律 `${}` 包裹（变量后紧跟全角标点时 $var 会被多字节
#      字节吞进变量名，导致展开为空）。
#   3) HPCC_SDK_DIR 环境变量可显式指定 SDK 根（自动探测不可靠时的可靠通道）。
set -u
FAIL=0

echo "== preflight: 驱动与 SDK =="

DRIVER_OK=0
[ -d /opt/htdriver ] && command -v ht-smi >/dev/null 2>&1 && DRIVER_OK=1
ls /dev/htgpu* >/dev/null 2>&1 && DRIVER_OK=1
if [ "$DRIVER_OK" -eq 1 ]; then
  echo "  [OK] 驱动在位"
else
  echo "  [MISS] 驱动缺失——请先安装 mars-driver 包后重试"
  FAIL=1
fi

# SDK 探测：HPCC_SDK_DIR 覆盖优先；否则 find 自遍历候选根（仅 HTHPCC，htcc 编译器）
SDK_DIR="${HPCC_SDK_DIR:-}"
if [ -z "$SDK_DIR" ]; then
  for d in /opt/hpcc /opt/hpcc-*; do
    [ -d "$d" ] || continue
    hit=$(find -L "$d" -maxdepth 3 -name htcc -type f 2>/dev/null | head -1)
    if [ -n "$hit" ]; then
      SDK_DIR="$d"
      break
    fi
  done
fi
if [ -n "$SDK_DIR" ]; then
  echo "  [OK] SDK 在位: ${SDK_DIR}"
else
  echo "  [MISS] SDK 缺失——请先安装 HTHPCC SDK；或显式指定：HPCC_SDK_DIR=/path/to/sdk"
  FAIL=1
fi

if [ "$FAIL" -ne 0 ]; then
  echo "preflight 失败：先装驱动与 SDK（系统级组件，按官方流程），再运行本包"
  exit 1
fi
exit 0
