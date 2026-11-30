<p align="center"><img src="assets/brand/app-icon.png" alt="Agent 沙漏-Usage & reset bar" width="112"></p>

# Agent 沙漏-Usage & reset bar

macOS 原生菜单栏工具，查看 Codex 额度、本机 token 活动，以及 Codex、Antigravity 和 Claude Code 的订阅用量。集中呈现当前读数、近期消耗、重置时间，并按当地小时使用近七天记录预测各订阅的用量。可选在 Mac 当地时间 22:00 接收额度晚报。

菜单栏下拉面板保留 **Codex usage 额度消耗曲线**。倒计时取正常周重置、有明确时间的 **Tibo reset** 公告和储备重置卡到期三者中最近的一项。储备卡需手动兑换。

**[English](README.md) · 简体中文 · [日本語](README.ja.md) · [한국어](README.ko.md)** · [下载 macOS 通用版](https://github.com/StarrHuang/agent-hourglass/releases/latest) · [安装与更新](docs/deployment.md)

需要 macOS 14+；通用版支持 Apple Silicon 和 Intel。Codex 功能需要安装并登录 Codex CLI。Antigravity 读数要求其桌面应用已打开并登录。Claude Code 读数为可选功能，可在应用的订阅页面中连接状态栏。

## 用量与预测

- **Codex 额度：**显示本机当前 Codex 登录账户返回的用量窗口，并区分有效、过期和不可用读数。
- **Antigravity：**显示已登录的 Antigravity 桌面应用返回的模型组共享额度；这是模型组额度，不是逐模型 token 总量。
- **Claude Code：**可选连接现有状态栏，以显示其报告的订阅窗口。启用连接时会保留已有状态栏内容。
- **七天预测：**按过去七天当地各小时的实测消耗，估算到各订阅重置时的用量。数据缺失或不足时保留未知状态。
- **22:00 晚报：**可选安排 macOS 当地时间通知；下一条排期使用最近可用读数。
- **本机 Codex token 活动：**按小时和模型查看已记录的会话用量。Token 活动与订阅额度分开统计，也可能包含多个账户或供应商。
- **重置雷达：**查看 [codex-reset.com](https://codex-reset.com/zh/) 的公开临时重置信号。全局信号不会改变个人额度，也不能证明个人账户已到账。

## 安装与更新

从公开仓库安装（无需登录 GitHub CLI）：

```sh
git clone https://github.com/StarrHuang/agent-hourglass.git
cd agent-hourglass
./scripts/install.sh
```

已有克隆仓库时，先退出应用，再依次运行 `git pull --ff-only` 和 `./scripts/install.sh`。也可从 [GitHub Releases](https://github.com/StarrHuang/agent-hourglass/releases/latest) 下载 `AgentHourglass-macOS-universal.zip` 与 `SHA256SUMS`，并将压缩包交给安装脚本。详细选项见[部署说明](docs/deployment.md)。

## 数据与隐私

额度观测和订阅预测历史保存在本机。应用不会上传个人额度历史或对话内容；Codex token 汇总读取本机会话用量元数据，不读取对话文本。公共重置雷达请求发送至 codex-reset.com，不包含个人额度或账户数据。更新应用不会清除本地文件或现有登录状态。

## 致谢与独立性

Agent 沙漏-Usage & reset bar 是独立社区项目，与 OpenAI、Google、Anthropic、Tibo 或 codex-reset.com 无隶属或官方背书关系。

- [codex-reset.com](https://codex-reset.com/zh/) 提供公共重置雷达与时间线。
- 紧凑额度卡片呈现参考了 Tokei；不包含 Tokei 源码或美术素材。
- [CodexBar](https://github.com/steipete/CodexBar) 提供了周期用量节奏比较和产品思路；本应用独立实现。
