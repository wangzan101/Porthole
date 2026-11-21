# Homebrew cask 模板 —— 发布到 GitHub Release 后，把此文件提交到
# homebrew/homebrew-cask 仓库（或你的 tap），即可 `brew install --cask android-mirror`。
#
# 发布前替换占位：
#   1. <你的用户名>   → GitHub 用户名
#   2. <DMG_SHA256>   → 运行 `shasum -a 256 dist/AndroidMirror.dmg` 的结果
#   3. 可选：补 homepage（仓库/主页地址）

cask "android-mirror" do
  version "0.1.0"
  sha256 "<DMG_SHA256>"

  url "https://github.com/<你的用户名>/scrcpy-native/releases/download/v#{version}/AndroidMirror.dmg"
  name "Android Mirror"
  desc "Mac 原生安卓镜像与控制（本地 USB/WiFi，复用 scrcpy-server）"
  homepage "https://github.com/<你的用户名>/scrcpy-native"

  depends_on macos: ">= :sonoma"

  app "AndroidMirror.app"

  zap trash: "~/Library/Preferences/io.github.wangzan101.androidmirror.plist"
end
