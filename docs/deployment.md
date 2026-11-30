# Install and update Agent 沙漏-Usage & reset bar

The app requires macOS 14 or later. `AgentHourglass-macOS-universal.zip` contains the app for Apple Silicon and Intel Macs. Releases are ad-hoc signed and are not notarized with an Apple Developer ID.

## Install and update

Clone the public repository and run the installer. It downloads the public release archive and checksum directly; GitHub CLI and GitHub sign-in are not required.

```sh
git clone https://github.com/StarrHuang/agent-hourglass.git
cd agent-hourglass
./scripts/install.sh
```

For an existing clone, quit Agent 沙漏-Usage & reset bar, update the checkout, and rerun the installer:

```sh
git pull --ff-only
./scripts/install.sh
```

The installer checks the release checksum, app signature, and CPU architecture, then installs to `~/Applications/Agent 沙漏-Usage & reset bar.app`. It refuses to update while the app is running. The app's local data and existing service sign-ins are stored separately from the app bundle.

To install a release archive you downloaded manually, keep `SHA256SUMS` beside the ZIP and run:

```sh
./scripts/install.sh --archive /path/to/AgentHourglass-macOS-universal.zip
```

Other options: `--destination DIRECTORY` chooses the install folder; `--no-launch` installs without opening the app.

Codex features require Codex CLI installed and signed in. Antigravity readings require the Antigravity desktop app to be open and signed in. Claude Code support is optional and can be connected from the app's subscription page.

## Build from source

Install Xcode or Command Line Tools with Swift 6, clone the public repository, and build:

```sh
git clone https://github.com/StarrHuang/agent-hourglass.git
cd agent-hourglass
./scripts/build-app.sh
open 'dist/Agent 沙漏-Usage & reset bar.app'
```

To build the universal app and package a release locally:

```sh
./scripts/build-app.sh --universal
./scripts/package-release.sh
```

The release archive and checksum are written under `dist/`. Published release artifacts are produced by GitHub Actions from a version tag matching `VERSION`.

---

# 安装与更新 Agent 沙漏-Usage & reset bar（简体中文）

应用需要 macOS 14 或更新版本。`AgentHourglass-macOS-universal.zip` 支持 Apple Silicon 和 Intel。发布包使用 ad-hoc 签名，尚未使用 Apple Developer ID 公证。

## 安装与更新

克隆公开仓库并运行安装器。安装器会直接下载公开 Release 压缩包和校验文件，无需 GitHub CLI 或登录 GitHub。

```sh
git clone https://github.com/StarrHuang/agent-hourglass.git
cd agent-hourglass
./scripts/install.sh
```

已有克隆仓库时，退出 Agent 沙漏-Usage & reset bar，更新代码后重新运行安装器：

```sh
git pull --ff-only
./scripts/install.sh
```

安装器会校验 Release 校验和、应用签名和 CPU 架构，并安装到 `~/Applications/Agent 沙漏-Usage & reset bar.app`。应用运行时不会执行更新。应用数据和服务登录状态保存在应用包之外。

若已手动下载 Release 压缩包，请将 `SHA256SUMS` 与 ZIP 放在同一目录，再运行：

```sh
./scripts/install.sh --archive /path/to/AgentHourglass-macOS-universal.zip
```

其他选项：`--destination DIRECTORY` 指定安装目录；`--no-launch` 安装后不自动打开应用。

Codex 功能需要安装并登录 Codex CLI。Antigravity 读数要求 Antigravity 桌面应用已打开并登录。Claude Code 为可选功能，可在应用的订阅页面连接。

## 从源码构建

安装包含 Swift 6 的 Xcode 或 Command Line Tools，克隆公开仓库后构建：

```sh
git clone https://github.com/StarrHuang/agent-hourglass.git
cd agent-hourglass
./scripts/build-app.sh
open 'dist/Agent 沙漏-Usage & reset bar.app'
```

要构建通用版并在本机打包：

```sh
./scripts/build-app.sh --universal
./scripts/package-release.sh
```

压缩包和校验文件写入 `dist/`。公开 Release 由 GitHub Actions 从与 `VERSION` 相符的版本标签生成。

---

# Agent 沙漏-Usage & reset bar のインストールと更新（日本語）

macOS 14 以降が必要です。`AgentHourglass-macOS-universal.zip` は Apple Silicon と Intel の両方に対応します。リリースは ad-hoc 署名で、Apple Developer ID による公証はありません。

## インストールと更新

公開リポジトリをクローンしてインストーラーを実行します。インストーラーは公開リリースのアーカイブとチェックサムを直接ダウンロードするため、GitHub CLI や GitHub へのサインインは不要です。

```sh
git clone https://github.com/StarrHuang/agent-hourglass.git
cd agent-hourglass
./scripts/install.sh
```

既存のクローンを更新する場合は、Agent 沙漏-Usage & reset bar を終了し、チェックアウトを更新してインストーラーを再実行します。

```sh
git pull --ff-only
./scripts/install.sh
```

インストーラーはリリースのチェックサム、アプリ署名、CPU アーキテクチャを確認し、`~/Applications/Agent 沙漏-Usage & reset bar.app` にインストールします。アプリが起動中の場合は更新しません。アプリデータとサービスのサインイン情報はアプリバンドル外に保存されます。

リリースアーカイブを手動でダウンロードした場合は、`SHA256SUMS` を ZIP と同じフォルダーに置いて、次を実行します。

```sh
./scripts/install.sh --archive /path/to/AgentHourglass-macOS-universal.zip
```

その他のオプション：`--destination DIRECTORY` はインストール先を指定し、`--no-launch` はインストール後にアプリを起動しません。

Codex 機能には Codex CLI のインストールとサインインが必要です。Antigravity の読み取りにはデスクトップアプリを起動してサインインしてください。Claude Code は任意機能で、アプリのサブスクリプション画面から接続できます。

## ソースからビルド

Swift 6 を含む Xcode または Command Line Tools を用意し、公開リポジトリをクローンしてビルドします。

```sh
git clone https://github.com/StarrHuang/agent-hourglass.git
cd agent-hourglass
./scripts/build-app.sh
open 'dist/Agent 沙漏-Usage & reset bar.app'
```

ユニバーサル版をビルドしてローカルでパッケージする場合：

```sh
./scripts/build-app.sh --universal
./scripts/package-release.sh
```

アーカイブとチェックサムは `dist/` に出力されます。公開リリースは `VERSION` と一致するバージョンタグから GitHub Actions が生成します。

---

# Agent 沙漏-Usage & reset bar 설치 및 업데이트 (한국어)

macOS 14 이상이 필요합니다. `AgentHourglass-macOS-universal.zip`은 Apple Silicon과 Intel Mac을 모두 지원합니다. 릴리스는 ad-hoc 서명되어 있으며 Apple Developer ID 공증은 되지 않았습니다.

## 설치 및 업데이트

공개 저장소를 복제한 뒤 설치 프로그램을 실행합니다. 설치 프로그램은 공개 릴리스 압축 파일과 체크섬을 직접 내려받으므로 GitHub CLI나 GitHub 로그인이 필요하지 않습니다.

```sh
git clone https://github.com/StarrHuang/agent-hourglass.git
cd agent-hourglass
./scripts/install.sh
```

기존 복제본을 업데이트할 때는 Agent 沙漏-Usage & reset bar를 종료하고 체크아웃을 업데이트한 다음 설치 프로그램을 다시 실행합니다.

```sh
git pull --ff-only
./scripts/install.sh
```

설치 프로그램은 릴리스 체크섬, 앱 서명, CPU 아키텍처를 확인한 뒤 `~/Applications/Agent 沙漏-Usage & reset bar.app`에 설치합니다. 앱이 실행 중이면 업데이트하지 않습니다. 앱 데이터와 서비스 로그인 정보는 앱 번들 외부에 저장됩니다.

릴리스 압축 파일을 직접 다운로드했다면 `SHA256SUMS`를 ZIP과 같은 폴더에 둔 다음 아래 명령을 실행합니다.

```sh
./scripts/install.sh --archive /path/to/AgentHourglass-macOS-universal.zip
```

추가 옵션: `--destination DIRECTORY`는 설치 폴더를 지정하고, `--no-launch`는 설치 후 앱을 열지 않습니다.

Codex 기능에는 Codex CLI 설치와 로그인이 필요합니다. Antigravity 수치를 읽으려면 데스크톱 앱을 열고 로그인해야 합니다. Claude Code는 선택 기능이며 앱 구독 화면에서 연결할 수 있습니다.

## 소스에서 빌드

Swift 6이 포함된 Xcode 또는 Command Line Tools를 설치한 뒤 공개 저장소를 복제하고 빌드합니다.

```sh
git clone https://github.com/StarrHuang/agent-hourglass.git
cd agent-hourglass
./scripts/build-app.sh
open 'dist/Agent 沙漏-Usage & reset bar.app'
```

유니버설 앱을 빌드하고 로컬에서 패키징하려면 다음을 실행합니다.

```sh
./scripts/build-app.sh --universal
./scripts/package-release.sh
```

압축 파일과 체크섬은 `dist/`에 생성됩니다. 공개 릴리스는 `VERSION`과 일치하는 버전 태그로 GitHub Actions에서 생성됩니다.
