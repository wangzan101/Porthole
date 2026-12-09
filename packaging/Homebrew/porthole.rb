cask "porthole" do
  version "1.0.0"
  sha256 "5fb3eca1b5b41160bbe3fb5e4a2816792eece8627d445efba0b2a084e6c6e1ab"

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
