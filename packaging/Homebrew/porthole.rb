# Homebrew cask 模板 —— 发布到 GitHub Release 后，把此文件提交到
# homebrew/homebrew-cask 仓库（或你的 tap），即可 `brew install --cask porthole`。
#
# 发布前替换占位：
#   1. <你的用户名>   → GitHub 用户名
#   2. <DMG_SHA256>   → 运行 `shasum -a 256 dist/Porthole.dmg` 的结果

cask "porthole" do
  version "0.1.0"
  sha256 "<DMG_SHA256>"

  url "https://github.com/<你的用户名>/porthole/releases/download/v#{version}/Porthole.dmg"
  name "Porthole"
  desc "Mirror and control Android phones over USB or Wi-Fi"
  homepage "https://github.com/<你的用户名>/porthole"

  depends_on macos: ">= :sequoia"

  app "Porthole.app"

  zap trash: "~/Library/Preferences/io.github.wangzan101.porthole.plist"
end
