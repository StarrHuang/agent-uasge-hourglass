cask "agent-uasge-hourglass" do
  version "0.23.0"
  sha256 "ba337fff18d42f049f803b718f07fad47678dc46a1e12c32a2cbf06af674b1ac"

  url "https://github.com/StarrHuang/agent-uasge-hourglass/releases/download/v#{version}/AgentUasgeHourglass-macOS-universal.zip"
  name "Agent uasge Hourglass"
  desc "Menu bar quota and reset countdown for Codex, Antigravity, and Claude Code"
  homepage "https://github.com/StarrHuang/agent-uasge-hourglass"

  depends_on macos: ">= :sonoma"

  app "Agent uasge Hourglass.app"
end
