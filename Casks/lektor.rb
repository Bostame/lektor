cask "lektor" do
  version "0.9.0"
  sha256 "c0a1b45486265bed7f5acf080acd8fac16434e6755d1a6226ae09845c2f48f7e"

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
