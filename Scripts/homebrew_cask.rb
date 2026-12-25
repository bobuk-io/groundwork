cask "groundwork" do
  version "@VERSION@"
  sha256 "@SHA256@"

  url "https://github.com/bobuk-io/groundwork/releases/download/v#{version}/Groundwork-#{version}-universal.zip"
  name "Groundwork"
  desc "Checklist that makes a new computer ready for code"
  homepage "https://bobuk.io/apps/groundwork/"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sonoma

  app "Groundwork.app"
  binary "#{appdir}/Groundwork.app/Contents/MacOS/Groundwork", target: "groundwork"

  zap trash: [
    "~/.config/groundwork",
    "~/Library/Preferences/io.bobuk.groundwork.plist",
    "~/Library/Saved Application State/io.bobuk.groundwork.savedState",
  ]
end
