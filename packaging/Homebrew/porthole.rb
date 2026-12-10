cask "porthole" do
  version "1.0.2"
  sha256 "c054397d6a5720bc5071f76078f389b2318ab4c359eb1404b60c1f71d5454122"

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
