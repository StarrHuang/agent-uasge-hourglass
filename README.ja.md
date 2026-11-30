<p align="center"><img src="assets/brand/app-icon.png" alt="Agent 沙漏-Usage & reset bar" width="112"></p>

# Agent 沙漏-Usage & reset bar

macOS のメニューバーで Codex のクォータ、ローカルのトークン使用状況、Codex・Antigravity・Claude Code のサブスクリプション使用量を確認できるネイティブアプリです。現在の値、最近の消費量、リセット時刻に加え、過去 7 日間の時間帯別実績から各サブスクリプションの使用量を予測します。Mac の現地時間 22:00 に配信する夜間レポートも任意で設定できます。

メニューバーを開くと **Codex usage の推移**を確認できます。カウントダウンには週次リセット、時刻が公表された **Tibo reset**、リセットカードの有効期限のうち、最も早いものを表示します。カードの引き換えは手動です。

**[English](README.md) · [简体中文](README.zh-CN.md) · 日本語 · [한국어](README.ko.md)** · [macOS 版をダウンロード](https://github.com/StarrHuang/agent-hourglass/releases/latest) · [インストールと更新](docs/deployment.md)

macOS 14 以降が必要です。ユニバーサル版は Apple Silicon と Intel に対応します。Codex 機能には Codex CLI のインストールとサインインが必要です。Antigravity の読み取りには、デスクトップアプリを起動してサインインしてください。Claude Code の読み取りは任意で、アプリのサブスクリプション画面からステータスラインを接続します。

## 使用状況と予測

- **Codex クォータ：**この Mac の Codex サインインから返された使用枠を表示し、有効・古い・取得できない状態を区別します。
- **Antigravity：**サインイン済みの Antigravity デスクトップアプリが返すモデルグループ共有クォータを表示します。モデルごとのトークン合計ではありません。
- **Claude Code：**既存のステータスラインを任意で接続し、報告されたサブスクリプション枠を表示します。接続時も既存のステータスライン内容を保持します。
- **7 日間予測：**過去 7 日間の現地時間ごとの消費実績から、各サブスクリプションのリセットまでの使用量を推定します。観測が不足している場合は不明のまま表示します。
- **22:00 の夜間レポート：**macOS の現地時間で通知を任意設定できます。次の通知には最新の利用可能な読み取り値を使います。
- **ローカルの Codex トークン使用状況：**記録されたセッション使用量を時間帯・モデル別に表示します。サブスクリプションクォータとは別で、複数のアカウントやプロバイダーが含まれる場合があります。
- **リセットレーダー：**[codex-reset.com](https://codex-reset.com/) の公開一時リセット情報を確認できます。公開情報は個人のクォータを変更せず、アカウントへの反映を証明するものでもありません。

## インストールと更新

新規クローンからインストールできます（GitHub CLI のサインインは不要です）。

```sh
git clone https://github.com/StarrHuang/agent-hourglass.git
cd agent-hourglass
./scripts/install.sh
```

既存のクローンを更新する場合は、アプリを終了してから `git pull --ff-only` を実行し、続けて `./scripts/install.sh` を実行します。[GitHub Releases](https://github.com/StarrHuang/agent-hourglass/releases/latest) から `AgentHourglass-macOS-universal.zip` と `SHA256SUMS` を取得し、インストーラーにアーカイブを渡す方法もあります。詳細は[デプロイ手順](docs/deployment.md)をご覧ください。

## データとプライバシー

クォータの観測値とサブスクリプション予測の履歴はこの Mac に保存されます。個人のクォータ履歴や会話内容はアップロードしません。Codex のトークン集計にはローカルのセッション使用量メタデータを使い、会話テキストは読みません。公開リセットレーダーへのリクエストに個人のクォータやアカウント情報は含まれません。更新してもローカルファイルや既存のサインイン状態は保持されます。

## クレジットと独立性

Agent 沙漏-Usage & reset bar は独立したコミュニティプロジェクトであり、OpenAI、Google、Anthropic、Tibo、codex-reset.com の公式製品ではなく、提携関係もありません。

- 公開リセットレーダーとタイムラインは [codex-reset.com](https://codex-reset.com/) が提供しています。
- コンパクトなクォータカードの表示は Tokei に着想を得ています。Tokei のソースコードやアートワークは含みません。
- [CodexBar](https://github.com/steipete/CodexBar) の期間別ペース比較と製品アイデアを参考にしています。実装は独自です。
