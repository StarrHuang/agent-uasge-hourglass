# Agent uasge Hourglass

[English](README.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md)

## Will your quota last until the next reset?

See how much Codex, Claude Code and Antigravity quota you have left, and which window closes first, right in the Mac menu bar.

![Dashboard and menu bar with sample data](assets/preview/en.jpg)

## Install on macOS 14 or later

```sh
curl -fsSL https://raw.githubusercontent.com/StarrHuang/agent-uasge-hourglass/installer-v3/scripts/install.sh | bash
```

The installer verifies the download, quits the running copy, and replaces it in place. A first install goes in your Applications folder. The release is ad-hoc signed and has not been notarized by Apple.

[Releases](https://github.com/StarrHuang/agent-uasge-hourglass/releases/latest) · [Installation, updates and source builds](docs/deployment.md) · [License Apache-2.0](LICENSE)

<details>
<summary>Homebrew</summary>

```sh
brew tap StarrHuang/agent-uasge-hourglass https://github.com/StarrHuang/agent-uasge-hourglass.git
brew install --cask StarrHuang/agent-uasge-hourglass/agent-uasge-hourglass
```

Update an existing Homebrew installation with

```sh
brew update && brew upgrade --cask StarrHuang/agent-uasge-hourglass/agent-uasge-hourglass
```

</details>

## What to watch

- Compare the remaining balance and reset countdown across subscriptions. Select a provider to see its recorded quota curve.
- The forecast uses your last seven days of observed activity by local hour. Quiet hours count differently from busy ones. Gaps in history can leave the forecast unknown.
- Get an optional 22:00 local quota report. The Codex reset radar also flags a timed Tibo announcement or an expiring banked reset card. Automatic redemption is optional and off by default; enable it in the card panel. It works with the signed-in Codex CLI while the app is running and the Mac is awake, and only attempts eligible cards in their final 10 minutes. The server may reject redemption.
- Your quota history stays on this Mac. The app contacts codex-reset.com for public signals and GitHub for release checks.

## Connect a subscription

Sign in to Codex CLI for hourly model usage, or connect Claude Code’s status line under Providers. For Antigravity, sign in to the official CLI and check `agy usage --json`. Hourglass verifies the Google signature and reads the shared weekly and five-hour limits for each model group. Older desktop builds are supported when the CLI is absent.

When Gemini has quota to spare near reset, the menu shows the estimated balance or the current reading if history is limited. Under **Antigravity**, select an idle CLI conversation and confirm one review in that same conversation. Hourglass uses Plan mode and disables extra AI credits for this request. Opening the panel sends no prompt. Codex conversations are never forwarded.

## Credits and independence

Agent uasge Hourglass is an independent community project, not affiliated with or endorsed by OpenAI, Google, Anthropic, Tibo, or codex-reset.com.

- [codex-reset.com](https://codex-reset.com/) provides the public reset radar and timeline.
- The compact quota-card presentation was inspired by Tokei. No Tokei source code or artwork is included.
- [CodexBar](https://github.com/steipete/CodexBar) informed the quota-window pace comparison and product ideas; this app's implementation is independent.
