cask "blindchat" do
  version "1.9"
  sha256 "12564dda1a40075f0cb150435aef9b452fa1a3fb1fe775bfa29f84625cc0bf6d"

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
