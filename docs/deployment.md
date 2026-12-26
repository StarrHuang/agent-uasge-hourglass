# Install and update Agent uasge Hourglass

The app requires macOS 14 or later. `AgentUasgeHourglass-macOS-universal.zip` contains the app for Apple Silicon and Intel Macs. Releases are ad-hoc signed and are not notarized with an Apple Developer ID.

## Install and update

Run the installer from Terminal. It downloads the public release and verifies its checksum without requiring a GitHub sign-in.

```sh
curl -fsSL https://raw.githubusercontent.com/StarrHuang/agent-uasge-hourglass/installer-v3/scripts/install.sh | bash
```

For an existing clone, update the checkout and rerun the installer:

```sh
git pull --ff-only
./scripts/install.sh
```

After verifying the checksum, signature, identity and CPU architecture, the installer quits the running app and replaces it. It consolidates matching copies in the user and system Applications folders, and uses the user folder for a first installation. An explicit destination limits the upgrade to that directory. Local settings, history and sign-ins are preserved.

To install a release archive you downloaded manually, keep `SHA256SUMS` beside the ZIP and run:

```sh
./scripts/install.sh --archive /path/to/AgentUasgeHourglass-macOS-universal.zip
```

Other options: `--destination DIRECTORY` chooses the install folder; `--no-launch` installs without opening the app.

Codex requires a signed-in Codex CLI. For Antigravity, install and sign in to the official CLI. Verify `agy usage --json` and leave `agy` in `~/.local/bin`, `/opt/homebrew/bin` or `/usr/local/bin`. An older signed-in desktop client may also work when the CLI is absent. Connect Claude Code from Providers if needed.

## Build from source

Install Xcode or Command Line Tools with Swift 6, clone the public repository, and build:

```sh
git clone https://github.com/StarrHuang/agent-uasge-hourglass.git
cd agent-uasge-hourglass
./scripts/build-app.sh
open 'dist/Agent uasge Hourglass.app'
```

To build the universal app and package a release locally:

```sh
./scripts/build-app.sh --universal
./scripts/package-release.sh
```

The release archive and checksum are written under `dist/`. Published release artifacts are produced by GitHub Actions from a version tag matching `VERSION`.

---

# 安装与更新 Agent uasge Hourglass（简体中文）

应用需要 macOS 14 或更新版本。`AgentUasgeHourglass-macOS-universal.zip` 支持 Apple Silicon 和 Intel。发布包使用 ad-hoc 签名，尚未使用 Apple Developer ID 公证。

## 安装与更新

在终端运行下列命令。安装器会下载公开发布包并校验，无需登录 GitHub。

```sh
curl -fsSL https://raw.githubusercontent.com/StarrHuang/agent-uasge-hourglass/installer-v3/scripts/install.sh | bash
```

已有克隆仓库时，更新代码后重新运行安装器：

```sh
git pull --ff-only
./scripts/install.sh
```

安装器会校验 SHA-256、签名、应用身份和 CPU 架构，再退出运行中的旧版并原位替换。默认合并个人和系统“应用程序”文件夹中身份一致的副本。首次安装使用个人文件夹。显式指定安装目录时仅更新该目录。本机设置、历史和登录状态会保留。

若已手动下载 Release 压缩包，请将 `SHA256SUMS` 与 ZIP 放在同一目录，再运行：

```sh
./scripts/install.sh --archive /path/to/AgentUasgeHourglass-macOS-universal.zip
```

其他选项：`--destination DIRECTORY` 指定安装目录；`--no-launch` 安装后不自动打开应用。

Codex 功能需要登录 Codex CLI。Antigravity 请安装并登录官方 CLI，用 `agy usage --json` 验证额度，确保 `agy` 位于 `~/.local/bin`、`/opt/homebrew/bin` 或 `/usr/local/bin`。未安装 CLI 时仍兼容部分已登录的旧版桌面端。Claude Code 可按需在「提供方」中连接。

## 从源码构建

安装包含 Swift 6 的 Xcode 或 Command Line Tools，克隆公开仓库后构建：

```sh
git clone https://github.com/StarrHuang/agent-uasge-hourglass.git
cd agent-uasge-hourglass
./scripts/build-app.sh
open 'dist/Agent uasge Hourglass.app'
```

要构建通用版并在本机打包：

```sh
./scripts/build-app.sh --universal
./scripts/package-release.sh
```

压缩包和校验文件写入 `dist/`。公开 Release 由 GitHub Actions 从与 `VERSION` 相符的版本标签生成。

---

# Agent uasge Hourglass のインストールと更新（日本語）

macOS 14 以降が必要です。`AgentUasgeHourglass-macOS-universal.zip` は Apple Silicon と Intel の両方に対応します。リリースは ad-hoc 署名で、Apple Developer ID による公証はありません。

## インストールと更新

ターミナルでインストーラを実行します。公開リリースを取得してチェックサムを検証します。GitHub へのログインは不要です。

```sh
curl -fsSL https://raw.githubusercontent.com/StarrHuang/agent-uasge-hourglass/installer-v3/scripts/install.sh | bash
```

既存のクローンでは、チェックアウトを更新してインストーラーを再実行します。

```sh
git pull --ff-only
./scripts/install.sh
```

チェックサム、署名、アプリの識別情報、CPU アーキテクチャを確認後、起動中の旧版を終了して置き換えます。ユーザとシステムの「アプリケーション」フォルダ内にある同一アプリをまとめます。初回はユーザのフォルダを使います。保存先を指定した場合はそのフォルダのみが対象です。設定、履歴、ログイン情報は保持されます。

リリースアーカイブを手動でダウンロードした場合は、`SHA256SUMS` を ZIP と同じフォルダーに置いて、次を実行します。

```sh
./scripts/install.sh --archive /path/to/AgentUasgeHourglass-macOS-universal.zip
```

その他のオプション：`--destination DIRECTORY` はインストール先を指定し、`--no-launch` はインストール後にアプリを起動しません。

Codex CLI にログインしてください。Antigravity は公式 CLI にログインし、`agy usage --json` で動作を確認します。`agy` の場所は `~/.local/bin`、`/opt/homebrew/bin`、`/usr/local/bin` のいずれかです。CLI がない場合は一部の旧デスクトップ版にも対応します。Claude Code はプロバイダー画面から接続できます。

## ソースからビルド

Swift 6 を含む Xcode または Command Line Tools を用意し、公開リポジトリをクローンしてビルドします。

```sh
git clone https://github.com/StarrHuang/agent-uasge-hourglass.git
cd agent-uasge-hourglass
./scripts/build-app.sh
open 'dist/Agent uasge Hourglass.app'
```

ユニバーサル版をビルドしてローカルでパッケージする場合：

```sh
./scripts/build-app.sh --universal
./scripts/package-release.sh
```

アーカイブとチェックサムは `dist/` に出力されます。公開リリースは `VERSION` と一致するバージョンタグから GitHub Actions が生成します。

---

# Agent uasge Hourglass 설치 및 업데이트 (한국어)

macOS 14 이상이 필요합니다. `AgentUasgeHourglass-macOS-universal.zip`은 Apple Silicon과 Intel Mac을 모두 지원합니다. 릴리스는 ad-hoc 서명되어 있으며 Apple Developer ID 공증은 되지 않았습니다.

## 설치 및 업데이트

터미널에서 설치 스크립트를 실행하세요. GitHub 로그인 없이 공개 릴리스를 내려받고 체크섬을 검증합니다.

```sh
curl -fsSL https://raw.githubusercontent.com/StarrHuang/agent-uasge-hourglass/installer-v3/scripts/install.sh | bash
```

기존 저장소에서는 코드를 업데이트한 후 설치 프로그램을 다시 실행하세요.

```sh
git pull --ff-only
./scripts/install.sh
```

체크섬, 서명, 앱 식별 정보와 CPU 아키텍처를 확인한 뒤 실행 중인 앱을 종료하고 같은 위치에 새 버전을 설치합니다. 사용자 및 시스템 응용 프로그램 폴더에서 같은 앱의 복사본을 하나로 정리합니다. 처음에는 사용자 폴더에 설치하며, 대상을 지정하면 해당 폴더만 업데이트합니다. 설정, 사용 기록과 로그인 정보는 유지됩니다.

릴리스 압축 파일을 직접 다운로드했다면 `SHA256SUMS`를 ZIP과 같은 폴더에 둔 다음 아래 명령을 실행합니다.

```sh
./scripts/install.sh --archive /path/to/AgentUasgeHourglass-macOS-universal.zip
```

추가 옵션: `--destination DIRECTORY`는 설치 폴더를 지정하고, `--no-launch`는 설치 후 앱을 열지 않습니다.

Codex CLI에 로그인하세요. Antigravity는 공식 CLI에 로그인하고 `agy usage --json`으로 한도를 확인하세요. `agy`는 `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin` 중 한 곳에 있어야 합니다. CLI가 없으면 일부 이전 데스크톱 버전을 지원합니다. Claude Code는 제공업체 화면에서 연결할 수 있습니다.

## 소스에서 빌드

Swift 6이 포함된 Xcode 또는 Command Line Tools를 설치한 뒤 공개 저장소를 복제하고 빌드합니다.

```sh
git clone https://github.com/StarrHuang/agent-uasge-hourglass.git
cd agent-uasge-hourglass
./scripts/build-app.sh
open 'dist/Agent uasge Hourglass.app'
```

유니버설 앱을 빌드하고 로컬에서 패키징하려면 다음을 실행합니다.

```sh
./scripts/build-app.sh --universal
./scripts/package-release.sh
```

압축 파일과 체크섬은 `dist/`에 생성됩니다. 공개 릴리스는 `VERSION`과 일치하는 버전 태그로 GitHub Actions에서 생성됩니다.
