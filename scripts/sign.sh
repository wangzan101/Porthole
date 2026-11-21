#!/bin/bash
# 签名 + 公证：Developer ID 签名 → notarytool 公证 → stapler 装订。
# 使用前配置（二选一：改下面默认占位，或用环境变量覆盖）：
#   DEV_ID_IDENTITY="Developer ID Application: 你的名字 (TEAMID)"
#   NOTARY_PROFILE="notarytool-profile"   # xcrun notarytool store-credentials 建立
set -euo pipefail
cd "$(dirname "$0")/.."

APP="dist/AndroidMirror.app"
ZIP="dist/AndroidMirror.zip"

IDENTITY="${DEV_ID_IDENTITY:-Developer ID Application: YOUR NAME (XXXXXXXXXX)}"
PROFILE="${NOTARY_PROFILE:-notarytool-profile}"

if [ ! -d "$APP" ]; then
  echo "先运行 bash scripts/package.sh 生成 $APP"
  exit 1
fi

if [[ "$IDENTITY" == *"YOUR NAME"* ]]; then
  echo "❌ 请先设置 Developer ID 证书名："
  echo "   export DEV_ID_IDENTITY='Developer ID Application: 你的名字 (TEAMID)'"
  echo "   （查看证书: security find-identity -v -p codesigning）"
  exit 1
fi

# 1. 签名内嵌 adb（bundle 内资源可执行文件，须先于 bundle 本身签名）
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP/Contents/Resources/adb"

# 2. 签名整个 app bundle
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"

# 3. 打包 zip 供公证
ditto -c -k --keepParent "$APP" "$ZIP"

# 4. 公证（提交并等待结果；PROFILE 用 notarytool store-credentials 预先建立）
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait

# 5. 装订（把公证票据钉进 app，用户首次启动不被 Gatekeeper 拦）
xcrun stapler staple "$APP"

echo "✅ 已签名并公证: $APP"
