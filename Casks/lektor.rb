cask "lektor" do
  version "0.7.6"
  sha256 "26bdbd92f6d177ce37228a21914d33ca8a646b09d22ed1016eefd5b7ea5b839e"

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

  caveats <<~EOS
    Lektor is open-source software distributed with ad-hoc code signing (not Apple-notarized).
    If macOS Gatekeeper blocks the first launch, either:
      1. Open System Settings -> Privacy & Security -> click "Open Anyway"
      2. Or run: xattr -dr com.apple.quarantine /Applications/Lektor.app
    (Or reinstall with: brew install --cask --no-quarantine lektor)
  EOS

  zap trash: [
    "~/Library/Preferences/dev.lektor.mac.plist",
    "~/Library/LaunchAgents/dev.lektor.gateway.plist",
  ]
end
