cask "agent-uasge-hourglass" do
  version "0.23.1"
  sha256 "cc5ccc44277691aac7d55c6914a9fcd75f7a69da4f15bcd7536cd9b87a7c257f"

  url "https://github.com/StarrHuang/agent-uasge-hourglass/releases/download/v#{version}/AgentUasgeHourglass-macOS-universal.zip"
  name "Agent uasge Hourglass"
  desc "Menu bar quota and reset countdown for Codex, Antigravity, and Claude Code"
  homepage "https://github.com/StarrHuang/agent-uasge-hourglass"

  depends_on macos: :sonoma

  app "Agent uasge Hourglass.app"
end
