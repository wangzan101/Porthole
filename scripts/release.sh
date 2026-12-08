#!/bin/bash
# 一键出正式版 DMG：通用版打包 → 签名公证 app → 做 DMG → 签名公证 DMG → 校验。
# 前置：钥匙串里有 Developer ID Application 证书，且已建好公证凭据（见 docs/distribution.md）。
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/notarize-lib.sh

DMG="dist/Porthole.dmg"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist.template)
IDENTITY=$(find_identity)
if [ -z "$IDENTITY" ]; then
  echo "❌ 钥匙串里没有 Developer ID Application 证书"
  exit 1
fi
echo "▶ 发布 Porthole $VERSION"

bash scripts/package.sh
bash scripts/sign.sh
bash scripts/make-dmg.sh

# DMG 本身也签名、公证、装订：用户双击 DMG 时不会弹「无法验证」
codesign --force --timestamp --sign "$IDENTITY" "$DMG"
notarize "$DMG"
xcrun stapler staple "$DMG"

# 校验：Gatekeeper 视角
spctl --assess --type execute --verbose dist/Porthole.app
spctl --assess --type open --context context:primary-signature --verbose "$DMG"
xcrun stapler validate "$DMG"

echo
echo "✅ Porthole $VERSION 发布包就绪: $DMG"
echo "   架构: $(lipo -archs dist/Porthole.app/Contents/MacOS/Porthole)"
echo "   sha256: $(shasum -a 256 "$DMG" | awk '{ print $1 }')"
