#!/bin/bash
# 签名 + 公证 .app：Developer ID 签名（hardened runtime）→ notarytool 公证 → stapler 装订。
# 证书自动从钥匙串里找，也可以用 DEV_ID_IDENTITY 指定；公证凭据见 docs/distribution.md。
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/notarize-lib.sh

APP="dist/Porthole.app"
ZIP="dist/Porthole.zip"

if [ ! -d "$APP" ]; then
  echo "先运行 bash scripts/package.sh 生成 $APP"
  exit 1
fi

IDENTITY=$(find_identity)
if [ -z "$IDENTITY" ]; then
  echo "❌ 钥匙串里没有 Developer ID Application 证书（security find-identity -v -p codesigning 查看）"
  exit 1
fi

# 1. 先签内嵌 adb（bundle 里的可执行文件要先于 bundle 本身签名）
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP/Contents/Resources/adb"

# 2. 签整个 app
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
codesign --verify --strict --deep "$APP"

# 3. 打 zip 提交公证，通过后把票据钉进 app（用户离线首次打开也不被拦）
ditto -c -k --keepParent "$APP" "$ZIP"
notarize "$ZIP"
rm -f "$ZIP"
xcrun stapler staple "$APP"

echo "✅ 已签名并公证: $APP"
