#!/bin/bash
# 打包 macOS .app：分别编译 arm64 / x86_64 → lipo 成通用版 → 组装 Porthole.app（可执行 + 资源 + Info.plist + 图标）。
set -euo pipefail
cd "$(dirname "$0")/.."

# 1. release 构建：Apple 芯片和 Intel 各编一份，合成通用版
swift build -c release --arch arm64
swift build -c release --arch x86_64

# 2. 组装 .app 目录结构
APP="dist/Porthole.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# 3. 可执行
lipo -create \
  .build/arm64-apple-macosx/release/Porthole \
  .build/x86_64-apple-macosx/release/Porthole \
  -output "$APP/Contents/MacOS/Porthole"

# 4. 资源（依赖内嵌）
cp Resources/adb "$APP/Contents/Resources/adb"
cp Resources/scrcpy-server.jar "$APP/Contents/Resources/scrcpy-server.jar"
cp Resources/LICENSE "$APP/Contents/Resources/LICENSE"
chmod +x "$APP/Contents/Resources/adb"

# 5. 图标（不存在则生成占位）
if [ ! -f Resources/AppIcon.icns ]; then
  bash scripts/make-icon.sh
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# 6. Info.plist
cp Resources/Info.plist.template "$APP/Contents/Info.plist"

echo "打包完成: $APP"
