#!/bin/bash
# pack.sh —— mars-hpcc-sdk-patches .run 打包
# 约定：mars-hpcc-dev-overview references/binary-package-install.md
# 用法：SDK_VERSION=<SDK版本> bash scripts/pack.sh
# 产物：dist/<项目名>-<VERSION>-hpcc<SDK版本>-x86_64.run（+ .sha256）
# fail-fast：VERSION/SDK_VERSION 缺失或含占位标识（none/empty/...）拒绝打包。
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
cd "$HERE"

VERSION="$(tr -d '[:space:]' < VERSION 2>/dev/null || true)"
[ -n "$VERSION" ] || { echo "FAIL: VERSION 缺失/空（fail-fast，禁占位）"; exit 1; }
SDK_VERSION="${SDK_VERSION:-}"
[ -n "$SDK_VERSION" ] || { echo "FAIL: SDK_VERSION 未注入（SDK_VERSION=x.y.z.w bash scripts/pack.sh）"; exit 1; }
case "${VERSION}${SDK_VERSION}" in
  *none*|*empty*|*null*|*undefined*|*unknown*|*placeholder*|*tbd*)
    echo "FAIL: 版本段含占位标识，拒绝打包"; exit 1 ;;
esac

PKG="mars-hpcc-sdk-patches-${VERSION}-hpcc${SDK_VERSION}-x86_64.run"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/payload"

# 1) payload = 仓库资产（打包机制 scripts/ 与产物 dist/ 不入包）
rsync -a --exclude '.git' --exclude 'dist' --exclude 'scripts' ./ "$STAGE/payload/"

# 2) 安装/卸载/环境模板
cp scripts/templates/uninstall.sh "$STAGE/payload/uninstall.sh"
cp scripts/templates/env.sh "$STAGE/payload/env.sh"
cp scripts/templates/preflight.sh "$STAGE/preflight.sh"
sed -e "s/@VERSION@/${VERSION}/g" -e "s/@SDK_VERSION@/${SDK_VERSION}/g" \
    scripts/templates/install.sh > "$STAGE/install.sh"
chmod +x "$STAGE/install.sh" "$STAGE/payload/uninstall.sh" "$STAGE/preflight.sh"

# 3) 自解压外壳（SKIP 自适应计算）+ payload
TAR="$STAGE/payload.tar.xz"
tar -cJ -f "$TAR" -C "$STAGE" install.sh preflight.sh payload
cat > "$STAGE/out.run" <<'EOF'
#!/bin/sh
# mars-hpcc-sdk-patches self-extracting installer
SKIP=$(awk '/^__PAYLOAD_BELOW__$/{print NR+1; exit}' "$0")
[ -n "$SKIP" ] || { echo "corrupt package: marker missing"; exit 1; }
tail -n +"$SKIP" "$0" | tar -xJ -C "${TMPDIR:-/tmp}" || exit 1
exec "${TMPDIR:-/tmp}/install.sh" "$@"
exit 0
__PAYLOAD_BELOW__
EOF
cat "$TAR" >> "$STAGE/out.run"

mkdir -p dist
mv "$STAGE/out.run" "dist/${PKG}"
chmod +x "dist/${PKG}"
sha256sum "dist/${PKG}" > "dist/${PKG}.sha256"

# 4) 交付前校验
echo "== 包名校验（占位标识门禁）=="
if printf '%s\n' "$PKG" | grep -qiE 'none|empty|null|undefined|unknown|placeholder|tbd'; then
  echo "FAIL: 包名含占位标识"; exit 1
fi
echo "OK: dist/${PKG} ($(stat -c%s "dist/${PKG}") bytes)"
cat "dist/${PKG}.sha256"
