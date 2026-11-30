# Agent uasge Hourglass

[English](README.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md)

## 次のリセットまで利用枠は足りますか？

Mac のメニューバーで Codex、Claude Code、Antigravity の残量を見比べ、どの利用枠が先にリセットされるか確認できます。

![サンプルデータを使ったダッシュボードとメニューバー](assets/preview/ja.jpg)

## macOS 14 以降にインストール

```sh
curl -fsSL https://raw.githubusercontent.com/StarrHuang/agent-uasge-hourglass/v0.23.1/scripts/install.sh | bash
```

更新前に旧版を終了してください。インストーラはダウンロードを検証し、ユニバーサルアプリをユーザの「アプリケーション」フォルダに配置します。配布版はアドホック署名済みで、Apple の公証は受けていません。

[ダウンロード](https://github.com/StarrHuang/agent-uasge-hourglass/releases/latest) · [インストール・更新・ソースからのビルド](docs/deployment.md) · [ライセンス Apache-2.0](LICENSE)

<details>
<summary>Homebrew</summary>

```sh
brew tap StarrHuang/agent-uasge-hourglass https://github.com/StarrHuang/agent-uasge-hourglass.git
brew install --cask StarrHuang/agent-uasge-hourglass/agent-uasge-hourglass
```

Homebrew でインストールした場合の更新コマンド

```sh
brew update && brew upgrade --cask StarrHuang/agent-uasge-hourglass/agent-uasge-hourglass
```

</details>

## メニューバーで確認できること

- 各サービスの残量とリセットまでの時間を一覧で確認できます。サービスを選ぶと、記録した残量の推移が表示されます。
- 過去 7 日間の時間帯別の消費量から、休息時間を考慮してリセット時の残量を予測します。記録が足りない場合は「不明」と表示します。
- 任意で現地時間 22:00 に残量レポートを受け取れます。Codex では日時が示された Tibo の臨時リセットと、手動で引き換えるリセットカードの期限も確認できます。
- 利用履歴は Mac 内に保存します。公開リセット情報は codex-reset.com、新しいバージョンの情報は GitHub から取得します。

## サブスクリプションを接続

Codex CLI にログインするか、ログイン済みの Antigravity を起動してください。Claude Code はサブスクリプション画面からステータスラインを接続できます。Antigravity はモデルグループの共有枠、ローカルの Codex セッションはモデル・時間帯別のトークン数を表示します。

## クレジットと独立性

Agent uasge Hourglass は独立したコミュニティプロジェクトであり、OpenAI、Google、Anthropic、Tibo、codex-reset.com の公式製品ではなく、提携関係もありません。

- 公開リセットレーダーとタイムラインは [codex-reset.com](https://codex-reset.com/) が提供しています。
- コンパクトなクォータカードの表示は Tokei に着想を得ています。Tokei のソースコードやアートワークは含みません。
- [CodexBar](https://github.com/steipete/CodexBar) の期間別ペース比較と製品アイデアを参考にしています。実装は独自です。
