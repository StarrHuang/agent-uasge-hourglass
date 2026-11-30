<p align="center"><img src="assets/brand/app-icon.png" alt="Agent 沙漏-Usage & reset bar" width="112"></p>

# Agent 沙漏-Usage & reset bar

A native macOS menu bar app for tracking your Codex quota, local token activity, and subscription usage from Codex, Antigravity, and Claude Code. View current readings, recent consumption, reset timing, and a seven-day, hour-by-hour forecast for each available subscription. An optional evening report is scheduled for 22:00 in your Mac's local time.

The menu bar popover keeps the **Codex usage curve** visible. The countdown targets the earliest weekly reset, timed **Tibo reset** announcement, or banked reset card expiry. Redeeming a card requires a manual action.

**English · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md)** · [Download for macOS](https://github.com/StarrHuang/agent-hourglass/releases/latest) · [Install and update](docs/deployment.md)

Requires macOS 14 or later. The universal release supports Apple Silicon and Intel Macs. Codex features require Codex CLI installed and signed in. Antigravity readings require its desktop app to be open and signed in. Claude Code readings are opt-in: connect its status line from the app's subscription page.

## Usage and forecasts

- **Codex quota:** show the usage windows returned for the current local Codex sign-in, with fresh, stale, and unavailable readings distinguished.
- **Antigravity:** display the shared model-group quota windows returned by the signed-in Antigravity desktop app. These are group quotas, not per-model token totals.
- **Claude Code:** optionally connect the existing status line to display its reported subscription windows. The app preserves the existing status-line content when enabling this connection.
- **Seven-day forecast:** estimate usage to each subscription reset from observed consumption by local hour over the previous seven days. Insufficient or missing observations remain unknown.
- **22:00 evening report:** optionally schedule a macOS notification in local time. The next scheduled report uses the latest available readings.
- **Local Codex token activity:** inspect recorded session usage by hour and model. Token activity is separate from subscription quota and may include more than one account or provider.
- **Reset radar:** follow public temporary-reset signals from [codex-reset.com](https://codex-reset.com/). Public signals do not change or prove an individual account's quota.

## Install or update

Install from a fresh clone (no GitHub CLI sign-in is needed):

```sh
git clone https://github.com/StarrHuang/agent-hourglass.git
cd agent-hourglass
./scripts/install.sh
```

For an existing clone, quit the app, then run `git pull --ff-only` followed by `./scripts/install.sh`. You can also download `AgentHourglass-macOS-universal.zip` and `SHA256SUMS` from [GitHub Releases](https://github.com/StarrHuang/agent-hourglass/releases/latest) and pass the archive to the installer; see [deployment instructions](docs/deployment.md).

## Data and privacy

Quota observations and subscription forecast history are stored locally on this Mac. The app does not upload personal quota history or conversation content. Codex token summaries use local usage metadata, not conversation text. Public reset-radar requests go to codex-reset.com and do not include personal quota or account data. Local files and existing sign-ins remain on this Mac when updating.

## Credits and independence

Agent 沙漏-Usage & reset bar is an independent community project, not affiliated with or endorsed by OpenAI, Google, Anthropic, Tibo, or codex-reset.com.

- [codex-reset.com](https://codex-reset.com/) provides the public reset radar and timeline.
- The compact quota-card presentation was inspired by Tokei. No Tokei source code or artwork is included.
- [CodexBar](https://github.com/steipete/CodexBar) informed the quota-window pace comparison and product ideas; this app's implementation is independent.
