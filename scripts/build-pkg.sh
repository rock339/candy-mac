#!/bin/zsh
# 构建未签名 pkg（默认）。若设置 PKG_SIGN_ID 则用 Developer ID Installer 签名。
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.1.0}"
IDENT="com.rock339.candy-mac"
ROOT="build/pkgroot"
DIST="dist"
PKG="$DIST/CandyMac-$VERSION-unsigned.pkg"

# 避免把扩展属性导出成 ._ 伴随文件。
export COPYFILE_DISABLE=1

if [ ! -d "build/CandyMac.app" ] || [ ! -x "build/bin/candyd" ]; then
  echo "缺少 App 或核心二进制，先执行 make app / make core"
  exit 1
fi

rm -rf "$ROOT"
mkdir -p "$ROOT/Applications" "$ROOT/Library/PrivilegedHelperTools" "$ROOT/Library/LaunchDaemons" "$DIST"

cp -R "build/CandyMac.app" "$ROOT/Applications/CandyMac.app"
cp "build/bin/candyd" "$ROOT/Library/PrivilegedHelperTools/com.rock339.candy.helper"
cp "packaging/com.rock339.candy.helper.plist" "$ROOT/Library/LaunchDaemons/com.rock339.candy.helper.plist"
chmod 0755 "$ROOT/Library/PrivilegedHelperTools/com.rock339.candy.helper"
chmod 0644 "$ROOT/Library/LaunchDaemons/com.rock339.candy.helper.plist"

chmod 0755 packaging/scripts/preinstall packaging/scripts/postinstall

pkgbuild \
  --root "$ROOT" \
  --scripts packaging/scripts \
  --identifier "$IDENT.helper" \
  --version "$VERSION" \
  --install-location / \
  "$DIST/candy-mac-component.pkg"

productbuild \
  --package "$DIST/candy-mac-component.pkg" \
  --identifier "$IDENT" \
  --version "$VERSION" \
  "$PKG"

rm -f "$DIST/candy-mac-component.pkg"

if [ -n "${PKG_SIGN_ID:-}" ]; then
  productsign --sign "$PKG_SIGN_ID" "$PKG" "$DIST/CandyMac-$VERSION.pkg"
  rm -f "$PKG"
  PKG="$DIST/CandyMac-$VERSION.pkg"
fi

echo "生成 $PKG"
