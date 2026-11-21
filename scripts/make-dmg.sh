#!/bin/bash
# 生成 DMG（含 /Applications 软链，方便拖拽安装）。
set -euo pipefail
cd "$(dirname "$0")/.."

APP="dist/AndroidMirror.app"
DMG="dist/AndroidMirror.dmg"

if [ ! -d "$APP" ]; then
  echo "先运行 bash scripts/package.sh 生成 $APP"
  exit 1
fi

STAGE=$(mktemp -d)
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

hdiutil create -volname "Android Mirror" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
rm -rf "$STAGE"

echo "✅ 生成: $DMG"
echo "   校验: shasum -a 256 $DMG   （填进 Homebrew cask 的 sha256）"
