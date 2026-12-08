#!/bin/bash
# 生成 App 图标：Resources/AppIcon.icns，以及 README 用的 docs/images/icon.png。
# 图形由 scripts/make-icon.swift 画（只用系统 CoreGraphics），每个尺寸单独渲染，不做缩放。
set -euo pipefail
cd "$(dirname "$0")/.."

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
ICONSET="$WORK/AppIcon.iconset"
mkdir -p "$ICONSET" docs/images

# 先编译一次，避免每个尺寸都重新解释脚本。
swiftc -O scripts/make-icon.swift -o "$WORK/make-icon"

for s in 16 32 128 256 512; do
  "$WORK/make-icon" "$ICONSET/icon_${s}x${s}.png" "$s"
  "$WORK/make-icon" "$ICONSET/icon_${s}x${s}@2x.png" $((s * 2))
done

iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns
"$WORK/make-icon" docs/images/icon.png 256
echo "生成 Resources/AppIcon.icns 和 docs/images/icon.png"
