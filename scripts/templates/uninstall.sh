#!/bin/bash
# uninstall.sh —— 纯净卸载（约定：binary-package-install.md §6）
# 只删本项目创建的内容：$ROOT 目录 + profile.d 标记块；不碰用户数据。
set -euo pipefail

ROOT=/opt/hpcc-patches
PROFILE=/etc/profile.d/hpcc-patches.sh
MARK="# >>> hpcc-patches (managed by $ROOT/uninstall.sh) >>>"
MARK_END="# <<< hpcc-patches <<<"

[ "$(id -u)" -eq 0 ] || { echo "需要 root 权限（sudo ./uninstall.sh）"; exit 1; }
[ -f "$ROOT/.installed" ] || { echo "未见 $ROOT/.installed——拒绝猜测删除范围，退出"; exit 1; }

echo "== 卸载 mars-hpcc-sdk-patches =="

# 1) 删除 profile.d 标记块（删后仅剩空白则删文件）
if [ -f "$PROFILE" ]; then
  if grep -qF "$MARK" "$PROFILE"; then
    sed -i "/$(printf '%s' "$MARK" | sed 's/[\/&]/\\&/g')/,/$(printf '%s' "$MARK_END" | sed 's/[\/&]/\\&/g')/d" "$PROFILE"
    # 仅剩空白/空行也视为空，删除文件（纯净卸载）
    if [ -z "$(tr -d '[:space:]' < "$PROFILE")" ]; then
      rm -f "$PROFILE"
    fi
    echo "  [OK] $PROFILE 标记块已清理"
  fi
fi

# 2) 按 manifest 核对（清单缺失时仅删 $ROOT，不扩散）
if [ -f "$ROOT/install-manifest.txt" ]; then
  echo "  manifest 在案（$(grep -vc '^#' "$ROOT/install-manifest.txt") 项）"
fi

# 3) 删除安装目录
rm -rf "$ROOT"
echo "  [OK] $ROOT 已删除"
echo "卸载完成（纯净：仅本项目内容）"
