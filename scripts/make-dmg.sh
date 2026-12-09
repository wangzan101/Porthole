#!/bin/bash
# 生成 DMG：打开后是一个带背景图的安装窗口，把 Porthole 拖到旁边的「应用程序」即可安装。
set -euo pipefail
cd "$(dirname "$0")/.."

APP="dist/Porthole.app"
DMG="dist/Porthole.dmg"

if [ ! -d "$APP" ]; then
  echo "先运行 bash scripts/package.sh 生成 $APP"
  exit 1
fi

# dmgbuild 直接写 Finder 的布局文件（.DS_Store），不用 AppleScript 去控制 Finder，打包时不会弹授权窗。
VENV=".build/dmgbuild-venv"
if [ ! -x "$VENV/bin/dmgbuild" ]; then
  python3 -m venv "$VENV"
  "$VENV/bin/pip" install -q --disable-pip-version-check "dmgbuild==1.6.5"
fi

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
swift scripts/make-dmg-background.swift "$WORK/background.png" 1
swift scripts/make-dmg-background.swift "$WORK/background@2x.png" 2

# 打包时会把盘挂在 /Volumes/Porthole，背景书签里记的就是这个路径；已经挂着一个同名盘会变成「Porthole 1」。
if [ -e /Volumes/Porthole ]; then
  echo "❌ /Volumes/Porthole 已经挂着，先推出它再打包"
  exit 1
fi

rm -f "$DMG"
# build-dmg.py 在 dmgbuild 外面包了一层，修正背景书签，macOS 26 才会显示背景（原因见文件开头）。
"$VENV/bin/python" scripts/build-dmg.py -s scripts/dmg-settings.py -D app="$APP" -D background="$WORK/background.png" "Porthole" "$DMG"

echo "✅ 生成: $DMG"
echo "   校验: shasum -a 256 $DMG   （填进 Homebrew cask 的 sha256）"
