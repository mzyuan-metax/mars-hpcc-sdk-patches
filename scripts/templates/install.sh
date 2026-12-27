#!/bin/bash
# install.sh —— .run 自解压后的安装入口（由外壳调用）
# 安装根：/opt/hpcc-patches（用户约定）；清单驱动、标记块 env、fail-fast。
set -euo pipefail

ROOT=/opt/hpcc-patches
PROFILE=/etc/profile.d/hpcc-patches.sh
PKG_VER="@VERSION@"
SDK_VER="@SDK_VERSION@"
TMP="$(cd "$(dirname "$0")" && pwd)"

[ "$(id -u)" -eq 0 ] || { echo "需要 root 权限（sudo ./$0）"; exit 1; }

# 0) 幂等保护：已安装默认拒绝覆盖
if [ -f "$ROOT/.installed" ]; then
  if [ "${1:-}" != "--force" ]; then
    echo "已安装（$ROOT/.installed）。先卸载：cd $ROOT && ./uninstall.sh；或 --force 覆盖"
    exit 1
  fi
  (cd "$ROOT" && ./uninstall.sh) || true
fi

# 1) preflight
"$TMP/preflight.sh"

# 2) 建目录 + 按 payload 安装
mkdir -p "$ROOT"
cp -r "$TMP/payload/." "$ROOT/"
chmod 755 "$ROOT/uninstall.sh" "$ROOT/preflight.sh" 2>/dev/null || true

# 2.5) 补丁族自动构建+安装钩子（当前：nvjitlink-shim——构建 libnvJitLink.so +
#      统一声明头 + MARS-PATCH-NVJITLINK-SHIM marker 幂等；preflight 已保证 SDK 在位）
if [ -x "$ROOT/patches/nvjitlink-shim/apply_shim.sh" ]; then
  echo "== 补丁族应用：nvjitlink-shim =="
  "$ROOT/patches/nvjitlink-shim/apply_shim.sh" --prefix "$ROOT" \
    || { echo "FAIL: nvjitlink-shim 应用失败"; exit 1; }
fi

# 3) env.sh 标记块注入（profile.d 唯一入口；不动 ~/.bashrc）
MARK="# >>> hpcc-patches (managed by $ROOT/uninstall.sh) >>>"
MARK_END="# <<< hpcc-patches <<<"
mkdir -p "$(dirname "$PROFILE")"
touch "$PROFILE"
if ! grep -qF "$MARK" "$PROFILE" 2>/dev/null; then
  cat >> "$PROFILE" <<EOF

$MARK
export HPCC_PATCHES_HOME=$ROOT
export CPLUS_INCLUDE_PATH="$ROOT/include\${CPLUS_INCLUDE_PATH:+:\$CPLUS_INCLUDE_PATH}"
export CPATH="$ROOT/include\${CPATH:+:\$CPATH}"
export LD_LIBRARY_PATH="$ROOT/lib\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
export PYTHONPATH="$ROOT/standin\${PYTHONPATH:+:\$PYTHONPATH}"
$MARK_END
EOF
fi

# 4) install-manifest.txt（卸载以此为准）
MANIFEST="$ROOT/install-manifest.txt"
{
  echo "# install-manifest（卸载逐行处理；生成于 $(date -u +%FT%TZ)）"
  echo "$ROOT"
  echo "$PROFILE"
} > "$MANIFEST"

# 5) .installed（sha256 = 安装树文件校验和，供完整性复核）
TREE_SHA=$(find "$ROOT" -type f ! -name '.installed' -exec sha256sum {} + 2>/dev/null | sha256sum | cut -d' ' -f1)
{
  echo "package=mars-hpcc-sdk-patches"
  echo "version=$PKG_VER"
  echo "sdk_version=$SDK_VER"
  echo "installed_at=$(date -u +%FT%TZ)"
  echo "tree_sha256=${TREE_SHA:-unknown}"
} > "$ROOT/.installed"

echo "安装完成：$ROOT（版本 $PKG_VER / SDK $SDK_VER）"
echo "生效：source $PROFILE"
