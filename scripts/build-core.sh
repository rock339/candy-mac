#!/bin/zsh
# 构建 candy 核心的通用二进制（arm64 + amd64）。
# 用法: scripts/build-core.sh [输出目录]
set -euo pipefail

cd "$(dirname "$0")/.."
OUT="${1:-build/bin}"
GO="${GO:-go}"

if ! command -v "$GO" >/dev/null 2>&1; then
  echo "找不到 go 命令，请安装 Go 1.22+ 或通过 GO=/path/to/go 指定" >&2
  exit 1
fi

mkdir -p "$OUT"

build() {
  local arch="$1"
  local target="$2"
  mkdir -p "$OUT/$arch"
  echo "构建 $target ($arch)"
  ( cd core && CGO_ENABLED=0 GOOS=darwin GOARCH="$arch" \
      "$GO" build -trimpath -ldflags "-s -w" -o "../$OUT/$arch/$target" "./cmd/$target" )
}

for arch in arm64 amd64; do
  build "$arch" candy-mac-core
  build "$arch" candyd
  build "$arch" candyd-ctl
done

for target in candy-mac-core candyd candyd-ctl; do
  lipo -create -output "$OUT/$target" "$OUT/arm64/$target" "$OUT/amd64/$target"
  echo "生成 $OUT/$target"
done
