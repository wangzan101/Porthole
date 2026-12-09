cask "porthole" do
  version "1.0.1"
  sha256 "85d801674cc4effe3b6d1768a45612976e738338b16a65daa8901ee988775bd6"

  url "https://github.com/wangzan101/Porthole/releases/download/v#{version}/Porthole.dmg"
  name "Porthole"
  desc "Mirror and control Android phones over USB or Wi-Fi"
  homepage "https://github.com/wangzan101/Porthole"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: :sequoia

  app "Porthole.app"

  zap trash: [
    "~/Library/Caches/io.github.wangzan101.porthole",
    "~/Library/HTTPStorages/io.github.wangzan101.porthole",
    "~/Library/Logs/Porthole",
    "~/Library/Preferences/io.github.wangzan101.porthole.plist",
    "~/Library/Saved Application State/io.github.wangzan101.porthole.savedState",
  ]
end
