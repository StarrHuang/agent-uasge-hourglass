cask "agent-uasge-hourglass" do
  version "0.25.1"
  sha256 "f89b9c226fe4f7855a61211d35bc79b4218fa0e232aa79ee6d8d1029ffff62f8"

  url "https://github.com/StarrHuang/agent-uasge-hourglass/releases/download/v#{version}/AgentUasgeHourglass-macOS-universal.zip"
  name "Agent uasge Hourglass"
  desc "Menu bar quota and reset countdown for Codex, Antigravity, and Claude Code"
  homepage "https://github.com/StarrHuang/agent-uasge-hourglass"

  depends_on macos: :sonoma

  app "Agent uasge Hourglass.app"

  uninstall quit: "local.codexreset.desktop"
end
