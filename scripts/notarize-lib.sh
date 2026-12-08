#!/bin/bash
# 共用函数，由 sign.sh / release.sh source 进来。

# 钥匙串里第一张 Developer ID Application 证书；可用环境变量 DEV_ID_IDENTITY 指定。
find_identity() {
  if [ -n "${DEV_ID_IDENTITY:-}" ]; then
    echo "$DEV_ID_IDENTITY"
    return
  fi
  security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ { print $2; exit }'
}

# 提交公证并等结果；不是 Accepted 就打印苹果给的日志并退出。
# 凭据用 xcrun notarytool store-credentials 预先存进钥匙串，名字默认 notarytool-profile。
notarize() {
  local file="$1"
  local profile="${NOTARY_PROFILE:-notarytool-profile}"
  local out id
  echo "⏳ 提交公证：$file（通常几分钟）"
  out=$(xcrun notarytool submit "$file" --keychain-profile "$profile" --wait 2>&1) || true
  echo "$out"
  id=$(echo "$out" | awk '/^  id: / { print $2; exit }')
  if ! echo "$out" | grep -q "status: Accepted"; then
    echo "❌ 公证没通过"
    [ -n "$id" ] && xcrun notarytool log "$id" --keychain-profile "$profile"
    exit 1
  fi
}
