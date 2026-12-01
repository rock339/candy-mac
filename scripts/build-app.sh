#!/bin/zsh
# 构建并组装 CandyMac.app（未签名，ad-hoc）。helper 需先由 build-core.sh 生成。
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="CandyMac"
VERSION="${VERSION:-0.1.0}"
BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"

echo "构建 Swift 界面（universal）"
swift build -c release --arch arm64 --arch x86_64 --package-path app
BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --package-path app --show-bin-path)"

if [ ! -x "$BUILD_DIR/bin/candyd" ]; then
  echo "核心二进制不存在，先构建"
  ./scripts/build-core.sh "$BUILD_DIR/bin"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Library/Helper"

cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
cp app/Resources/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

cp "$BUILD_DIR/bin/candyd" "$APP/Contents/Library/Helper/com.rock339.candy.helper"
cp packaging/com.rock339.candy.helper.plist "$APP/Contents/Library/Helper/"

# 开发态使用 ad-hoc 签名；正式分发由 build-pkg.sh 重新签名。
codesign --force --deep --sign - "$APP" >/dev/null

echo "生成 $APP"
