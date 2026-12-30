cask "hyssop" do
  version "VERSION"
  sha256 "SHA256"

  url "https://github.com/nathanhoulamy/hyssop/releases/download/v#{version}/Hyssop-#{version}.dmg"
  name "Hyssop"
  desc "Keyboard-driven PDF reader with Vim motions"
  homepage "https://github.com/nathanhoulamy/hyssop"

  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :sequoia

  app "Hyssop.app"
  binary "#{appdir}/Hyssop.app/Contents/MacOS/hyssop"

  zap trash: [
    "~/.config/hyssop",
    "~/Library/Preferences/org.hyssop.Hyssop.plist",
  ]

  caveats <<~EOS
    One more step: Hyssop isn't notarized by Apple, so macOS blocks it the first time.
      1. Open Hyssop and close the warning.
      2. Go to System Settings > Privacy & Security and click "Open Anyway".
    You may have to do this again after "brew upgrade", but not after Check for Updates in Hyssop.
  EOS
end
