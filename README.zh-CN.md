# Agent uasge Hourglass

[English](README.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md)

## 剩余额度能撑到下次重置吗？

在 Mac 菜单栏同时看 Codex、Claude Code 和 Antigravity 的剩余额度，知道哪个窗口最先到期。

![使用模拟数据的主窗口与菜单栏](assets/preview/zh.jpg)

## 安装到 macOS 14 或更高版本

```sh
curl -fsSL https://raw.githubusercontent.com/StarrHuang/agent-uasge-hourglass/installer-v3/scripts/install.sh | bash
```

安装器会先校验下载文件，再退出正在运行的旧版并原位替换。首次安装默认放在个人“应用程序”文件夹。发布包使用临时签名，尚未经 Apple 公证。

[下载](https://github.com/StarrHuang/agent-uasge-hourglass/releases/latest) · [安装、升级与源码构建](docs/deployment.md) · [许可证 Apache-2.0](LICENSE)

<details>
<summary>Homebrew</summary>

```sh
brew tap StarrHuang/agent-uasge-hourglass https://github.com/StarrHuang/agent-uasge-hourglass.git
brew install --cask StarrHuang/agent-uasge-hourglass/agent-uasge-hourglass
```

已通过 Homebrew 安装的用户可运行以下命令升级。

```sh
brew update && brew upgrade --cask StarrHuang/agent-uasge-hourglass/agent-uasge-hourglass
```

</details>

## 打开菜单栏，可以看到什么

- 对照三个订阅的余量和重置倒计时，点选服务即可查看已记录的额度消耗曲线。
- 按过去七天当地每个小时的实测消耗预测重置时余量，将休息和忙碌时段分别计入。历史覆盖不足时显示“未知”。
- 可选在当地时间 22:00 收到额度晚报。Codex 重置雷达会标记已给出时间的 Tibo 临时重置和即将到期的储备卡。自动兑换为可选功能，默认关闭，可在储备卡面板中启用；支持已登录的 Codex CLI。应用需保持运行且 Mac 保持唤醒，并且仅在卡片有效期最后 10 分钟内尝试符合服务端条件的卡片，兑换也可能被服务端拒绝。
- 个人额度历史保存在本机。应用向 codex-reset.com 查询公开重置信号，向 GitHub 查询新版本。

## 连接订阅

登录 Codex CLI 可看分小时、分模型的 token 明细。Claude Code 可在「提供方」中连接状态栏。Antigravity 请先登录官方 CLI，运行 `agy usage --json` 确认有读数。应用验证 Google 签名后读取各模型组的周额度和 5 小时额度。未安装 CLI 时仍兼容部分旧版桌面端。

Gemini 临近重置仍有富余时，菜单会提示预计余量。样本不足时只展示当前余量。在「Antigravity」中选择空闲 CLI 会话，确认后仅向原会话发送一次复核请求，使用计划模式并关闭额外 AI 点数抵扣。仅打开页面不会发送提示词，也不会转发 Codex 对话。

## 致谢与独立性

Agent uasge Hourglass 是独立社区项目，与 OpenAI、Google、Anthropic、Tibo 或 codex-reset.com 无隶属或官方背书关系。

- [codex-reset.com](https://codex-reset.com/zh/) 提供公共重置雷达与时间线。
- 紧凑额度卡片呈现参考了 Tokei；不包含 Tokei 源码或美术素材。
- [CodexBar](https://github.com/steipete/CodexBar) 提供了周期用量节奏比较和产品思路；本应用独立实现。
