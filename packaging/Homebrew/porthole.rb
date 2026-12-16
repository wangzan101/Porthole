cask "porthole" do
  version "1.0.3"
  sha256 "c9ac5cc99768d51433f4fa3ff4d61d3e03186765e37e3c603069cbd5f67e4867"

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
