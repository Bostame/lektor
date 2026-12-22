cask "lektor" do
  version "0.7.5"
  sha256 "022e5a8ec1d69511b79293a618031cbe14ecb8c18de273f6413e8a7c1f323765"

  url "https://github.com/Bostame/lektor/releases/download/v#{version}/Lektor-macOS-Universal-v#{version}.dmg"
  name "Lektor"
  desc "Private, local-first, open-source multilingual writing assistant"
  homepage "https://bostame.github.io/lektor/"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: ">= :ventura"

  app "Lektor.app"

  zap trash: [
    "~/Library/Preferences/dev.lektor.mac.plist",
    "~/Library/LaunchAgents/dev.lektor.gateway.plist",
  ]
end
