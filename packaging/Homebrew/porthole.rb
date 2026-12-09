# Homebrew cask 模板 —— 发布到 GitHub Release 后，把此文件提交到
# homebrew/homebrew-cask 仓库（或你的 tap），即可 `brew install --cask porthole`。
#
# 发布前替换占位：
#   <DMG_SHA256> → scripts/release.sh 最后打印的 sha256

cask "porthole" do
  version "1.0.0"
  sha256 "5fb3eca1b5b41160bbe3fb5e4a2816792eece8627d445efba0b2a084e6c6e1ab"

  url "https://github.com/wangzan101/Porthole/releases/download/v#{version}/Porthole.dmg"
  name "Porthole"
  desc "Mirror and control Android phones over USB or Wi-Fi"
  homepage "https://github.com/wangzan101/Porthole"

  # App 内置自动更新，brew upgrade 不再和它抢着替换。
  auto_updates true
  depends_on macos: ">= :sequoia"

  app "Porthole.app"

  zap trash: "~/Library/Preferences/io.github.wangzan101.porthole.plist"
end
