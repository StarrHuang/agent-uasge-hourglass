cask "agent-uasge-hourglass" do
  version "0.24.0"
  sha256 "fc5f5d98d84056f35d59c7777ad4c96b7f65d36ee3296d0505693d51325c2f1d"

  url "https://github.com/StarrHuang/agent-uasge-hourglass/releases/download/v#{version}/AgentUasgeHourglass-macOS-universal.zip"
  name "Agent uasge Hourglass"
  desc "Menu bar quota and reset countdown for Codex, Antigravity, and Claude Code"
  homepage "https://github.com/StarrHuang/agent-uasge-hourglass"

  depends_on macos: :sonoma

  app "Agent uasge Hourglass.app"

  uninstall quit: "local.codexreset.desktop"
end
