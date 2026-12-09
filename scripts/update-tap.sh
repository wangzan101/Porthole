#!/bin/bash
# 发布新版后同步 Homebrew tap（github.com/wangzan101/homebrew-tap）：
# 把 packaging/Homebrew/porthole.rb 的版本号和 sha256 改成这次发布的，再推到 tap 仓库的 Casks/porthole.rb。
#
#   bash scripts/update-tap.sh            # 版本取 Info.plist.template，sha256 取 GitHub Release 上的 Porthole.dmg
#
# 必须先在 GitHub 建好 v<版本> 的 Release；sha256 从线上文件算，保证和用户下载到的一致。
# tap 仓库的提交作者沿用本仓库最近一次提交的作者，不用本机全局的 git 身份。
set -euo pipefail
cd "$(dirname "$0")/.."

TAP_REPO="wangzan101/homebrew-tap"
CASK="packaging/Homebrew/porthole.rb"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist.template)
URL="https://github.com/wangzan101/Porthole/releases/download/v$VERSION/Porthole.dmg"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

echo "▶ 下载 $URL"
curl -fsSL -o "$WORK/Porthole.dmg" "$URL"
SHA=$(shasum -a 256 "$WORK/Porthole.dmg" | awk '{ print $1 }')
echo "  sha256: $SHA"

sed -i '' -E "s/^  version \".*\"/  version \"$VERSION\"/; s/^  sha256 \".*\"/  sha256 \"$SHA\"/" "$CASK"

AUTHOR_NAME=$(git log -1 --format=%an)
AUTHOR_EMAIL=$(git log -1 --format=%ae)

gh repo clone "$TAP_REPO" "$WORK/tap" -- --quiet
mkdir -p "$WORK/tap/Casks"
cp "$CASK" "$WORK/tap/Casks/porthole.rb"
cd "$WORK/tap"
if git diff --quiet && git diff --cached --quiet && [ -z "$(git status --porcelain)" ]; then
  echo "✅ tap 已经是 $VERSION，不用更新"
  exit 0
fi
git add Casks/porthole.rb
git -c user.name="$AUTHOR_NAME" -c user.email="$AUTHOR_EMAIL" commit -q -m "porthole $VERSION"
git push -q origin HEAD
echo "✅ tap 已更新到 Porthole $VERSION（记得把 $CASK 的改动也提交到本仓库）"
