# Agent uasge Hourglass

[English](README.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md)

## 次のリセットまで利用枠は足りますか？

Mac のメニューバーで Codex、Claude Code、Antigravity の残量を見比べ、どの利用枠が先にリセットされるか確認できます。

![サンプルデータを使ったダッシュボードとメニューバー](assets/preview/ja.jpg)

## macOS 14 以降にインストール

```sh
curl -fsSL https://raw.githubusercontent.com/StarrHuang/agent-uasge-hourglass/installer-v2/scripts/install.sh | bash
```

インストーラはダウンロードを検証し、起動中の旧版を終了して同じ場所に新版をインストールします。初回はユーザの「アプリケーション」フォルダに配置します。配布版はアドホック署名済みで、Apple の公証は受けていません。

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
- 任意で現地時間 22:00 に残量レポートを受け取れます。Codex では日時が示された Tibo の臨時リセットと、リセットカードの期限も確認できます。自動交換は任意機能で、初期状態ではオフです。カードパネルから有効にできます。ログイン済みの Codex CLI に対応し、アプリの起動中かつ Mac のスリープ解除中に、カードの有効期限の最後の 10 分間だけサーバー条件を満たすカードの交換を試みます。サーバーが交換を拒否する場合があります。
- 利用履歴は Mac 内に保存します。公開リセット情報は codex-reset.com、新しいバージョンの情報は GitHub から取得します。

## サブスクリプションを接続

Codex CLI にログインすると、モデル・時間帯別のトークン数を確認できます。Claude Code はプロバイダー画面でステータスラインを接続してください。Antigravity は公式 CLI にログインし、`agy usage --json` を確認します。Google の署名を検証してモデルグループごとの週と 5 時間の枠を読み取ります。CLI がない場合は一部の旧デスクトップ版にも対応します。

リセット前に Gemini の枠が余りそうなときは予測残量を、履歴が少ないときは現在の残量を表示します。**Antigravity** で待機中の CLI 会話を選び、確認すると元の会話に一度だけレビューを依頼します。計画モードで追加 AI クレジットを無効にします。画面を開くだけでは送信されません。Codex の会話も転送しません。

## クレジットと独立性

Agent uasge Hourglass は独立したコミュニティプロジェクトであり、OpenAI、Google、Anthropic、Tibo、codex-reset.com の公式製品ではなく、提携関係もありません。

- 公開リセットレーダーとタイムラインは [codex-reset.com](https://codex-reset.com/) が提供しています。
- コンパクトなクォータカードの表示は Tokei に着想を得ています。Tokei のソースコードやアートワークは含みません。
- [CodexBar](https://github.com/steipete/CodexBar) の期間別ペース比較と製品アイデアを参考にしています。実装は独自です。
