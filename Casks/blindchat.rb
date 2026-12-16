cask "blindchat" do
  version "1.8"
  sha256 "7f872a3851dbea0a7b21aaabb1ce722bb8db3cc30a12a1b666ea69a9eee08c19"

  url "https://github.com/JonasonB/blindchat/releases/download/v#{version}/BlindChat.zip"
  name "blindchat"
  desc "Incognito menu bar chat powered by your local Claude Code"
  homepage "https://github.com/JonasonB/blindchat"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: :sonoma

  app "blindchat.app"

  uninstall quit: "local.blindchat.app"

  zap trash: [
    "~/Library/Preferences/local.blindchat.app.plist",
    "~/Library/Saved Application State/local.blindchat.app.savedState",
  ]

  caveats <<~EOS
    blindchat needs Claude Code, installed and signed in:
      curl -fsSL https://claude.ai/install.sh | bash
      claude auth login
  EOS
end
