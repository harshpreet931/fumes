cask "fumes" do
  version "0.1.0"
  # Bump with packaging/homebrew/update-cask.sh from the fumes repo.
  sha256 "56eb91d6cfb653bf38d2fd3ed91d556f0df5b486c0fd331afa899c51a421f747"

  url "https://github.com/harshpreet931/fumes/releases/download/v#{version}/Fumes.zip"
  name "Fumes"
  desc "Menu bar meter for Claude usage limits"
  homepage "https://github.com/harshpreet931/fumes"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sequoia

  app "Fumes.app"

  uninstall quit: "com.harshpreet931.fumes"

  zap trash: [
    "~/Library/Caches/com.harshpreet931.fumes",
    "~/Library/HTTPStorages/com.harshpreet931.fumes",
    "~/Library/Preferences/com.harshpreet931.fumes.plist",
  ]

  caveats <<~EOS
    Fumes is ad-hoc signed but not notarized, so macOS blocks the first launch.
    To allow it:
      1. Open Fumes once (macOS will refuse to open it), then
      2. Go to System Settings > Privacy & Security and click "Open Anyway".
    You may need to repeat this after an upgrade.
  EOS
end
