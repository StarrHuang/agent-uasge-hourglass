#!/bin/bash
# Install/update the public Agent Hourglass release. User data stays in Application Support.
set -euo pipefail

repo='StarrHuang/agent-hourglass'
release_archive='AgentHourglass-macOS-universal.zip'
install_root="${CODEXRESET_INSTALL_DIR:-$HOME/Applications}"
archive=''
launch=1
language=''
usage() {
  help_language="${CODEXRESET_LANGUAGE:-${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}}"
  help_language="${help_language%%.*}"
  case "$help_language" in
    zh|zh-*|zh_*) printf '用法：%s [--archive release.zip] [--destination directory] [--no-launch]\n' "$0" ;;
    ja|ja-*|ja_*) printf '使い方: %s [--archive release.zip] [--destination directory] [--no-launch]\n' "$0" ;;
    ko|ko-*|ko_*) printf '사용법: %s [--archive release.zip] [--destination directory] [--no-launch]\n' "$0" ;;
    *) printf 'Usage: %s [--archive release.zip] [--destination directory] [--no-launch]\n' "$0" ;;
  esac
}
while [ "$#" -gt 0 ]; do
  case "$1" in
    --archive) [ "$#" -ge 2 ] || { usage >&2; exit 2; }; archive="$2"; shift 2 ;;
    --destination) [ "$#" -ge 2 ] || { usage >&2; exit 2; }; install_root="$2"; shift 2 ;;
    --no-launch) launch=0; shift ;;
    *) usage >&2; exit 2 ;;
  esac
done

language="${CODEXRESET_LANGUAGE:-${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}}"
language="${language%%.*}"
case "$language" in
  zh|zh-*|zh_*) language=zh ;;
  ja|ja-*|ja_*) language=ja ;;
  ko|ko-*|ko_*) language=ko ;;
  *) language=en ;;
esac
msg() {
  case "$language:$1" in
    en:usage) printf 'Usage: %s [--archive release.zip] [--destination directory] [--no-launch]\n' "$2" ;;
    zh:usage) printf '用法：%s [--archive release.zip] [--destination directory] [--no-launch]\n' "$2" ;;
    ja:usage) printf '使い方: %s [--archive release.zip] [--destination directory] [--no-launch]\n' "$2" ;;
    ko:usage) printf '사용법: %s [--archive release.zip] [--destination directory] [--no-launch]\n' "$2" ;;
    en:platform) printf 'This installer supports macOS only.' ;;
    zh:platform) printf '此安装程序仅支持 macOS。' ;;
    ja:platform) printf 'このインストーラーは macOS のみ対応しています。' ;;
    ko:platform) printf '이 설치 프로그램은 macOS만 지원합니다.' ;;
    en:version) printf 'macOS 14 or later is required.' ;;
    zh:version) printf '需要 macOS 14 或更新版本。' ;;
    ja:version) printf 'macOS 14 以降が必要です。' ;;
    ko:version) printf 'macOS 14 이상이 필요합니다.' ;;
    en:archive_missing) printf 'The release archive was not found.' ;;
    zh:archive_missing) printf '未找到发布安装包。' ;;
    ja:archive_missing) printf 'リリースのインストーラーが見つかりません。' ;;
    ko:archive_missing) printf '릴리스 설치 파일을 찾을 수 없습니다.' ;;
    en:checksum) printf 'The release checksum is missing, ambiguous, or does not match.' ;;
    zh:checksum) printf '发布校验和缺失、有歧义或不匹配。' ;;
    ja:checksum) printf 'リリースのチェックサムがないか、重複しているか、一致しません。' ;;
    ko:checksum) printf '릴리스 체크섬이 없거나 모호하거나 일치하지 않습니다.' ;;
    en:bundle) printf 'The archive must contain one signed Agent Hourglass app with the expected identity.' ;;
    zh:bundle) printf '安装包必须包含一个签名有效且身份符合预期的 Agent Hourglass 应用。' ;;
    ja:bundle) printf 'アーカイブには、署名と識別情報が正しい Agent Hourglass アプリが1つ必要です。' ;;
    ko:bundle) printf '아카이브에는 서명과 앱 식별 정보가 올바른 Agent Hourglass 앱 하나가 있어야 합니다.' ;;
    en:arch) printf 'The release does not support this Mac CPU architecture.' ;;
    zh:arch) printf '发布包不支持本机 CPU 架构。' ;;
    ja:arch) printf 'このリリースはこの Mac の CPU アーキテクチャに対応していません。' ;;
    ko:arch) printf '이 릴리스는 이 Mac의 CPU 아키텍처를 지원하지 않습니다.' ;;
    en:identity) printf 'Refusing to replace an app at the target path because its identity is not recognized.' ;;
    zh:identity) printf '目标路径已有身份不匹配的应用，已拒绝覆盖。' ;;
    ja:identity) printf '保存先に識別情報が一致しないアプリがあるため、上書きを拒否しました。' ;;
    ko:identity) printf '대상 경로의 앱 식별 정보가 일치하지 않아 덮어쓰기를 거부했습니다.' ;;
    en:running) printf 'Quit Agent 沙漏-Usage & reset bar from the menu bar before installing or updating.' ;;
    zh:running) printf '安装或更新前，请先从菜单栏退出 Agent 沙漏-Usage & reset bar。' ;;
    ja:running) printf 'インストールまたは更新の前に、メニューバーから Agent 沙漏-Usage & reset bar を終了してください。' ;;
    ko:running) printf '설치 또는 업데이트하기 전에 메뉴 막대에서 Agent 沙漏-Usage & reset bar를 종료하세요.' ;;
    en:installed) printf 'Installed Agent 沙漏-Usage & reset bar %s: %s\n' "$2" "$3" ;;
    zh:installed) printf '已安装 Agent 沙漏-Usage & reset bar %s：%s\n' "$2" "$3" ;;
    ja:installed) printf 'Agent 沙漏-Usage & reset bar %s をインストールしました: %s\n' "$2" "$3" ;;
    ko:installed) printf 'Agent 沙漏-Usage & reset bar %s 설치 완료: %s\n' "$2" "$3" ;;
  esac
}
fail() { msg "$1" >&2; exit 1; }

[ "$(uname -s)" = Darwin ] || fail platform
mac_version=$(sw_vers -productVersion)
[ "${mac_version%%.*}" -ge 14 ] || fail version

work=$(mktemp -d "${TMPDIR:-/tmp}/agent-hourglass-install.XXXXXX")
staging=''
committed=0
new_target_moved=0
preserve_staging=0
target="$install_root/Agent 沙漏-Usage & reset bar.app"
originals=()
moved_originals=()
moved_paths=()
cleanup() {
  if [ "$committed" -eq 0 ] && [ -n "$staging" ]; then
    if [ "$new_target_moved" -eq 1 ] && [ -e "$target" ]; then
      if [ -d "$target" ] && [ ! -L "$target" ] && [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$target/Contents/Info.plist" 2>/dev/null || true)" = 'local.codexreset.desktop' ]; then
        if mv "$target" "$staging/failed-install.app"; then new_target_moved=0; else preserve_staging=1; fi
      else
        preserve_staging=1
      fi
    fi
    for i in "${!moved_originals[@]}"; do
      if [ -e "${moved_paths[$i]}" ]; then
        if [ ! -e "${moved_originals[$i]}" ]; then
          if ! mv "${moved_paths[$i]}" "${moved_originals[$i]}"; then preserve_staging=1; fi
        else
          preserve_staging=1
        fi
      fi
    done
  fi
  [ -z "$staging" ] || [ "$preserve_staging" -eq 1 ] || rm -rf "$staging"
  rm -rf "$work"
}
trap cleanup EXIT

if [ -z "$archive" ]; then
  release_url="https://github.com/$repo/releases/latest/download"
  archive="$work/$release_archive"
  curl --fail --location --silent --show-error --output "$archive" "$release_url/$release_archive"
  curl --fail --location --silent --show-error --output "$work/SHA256SUMS" "$release_url/SHA256SUMS"
else
  [ -f "$archive" ] || fail archive_missing
  source_dir=$(cd "$(dirname "$archive")" && pwd)
  cp "$archive" "$work/$release_archive"
  cp "$source_dir/SHA256SUMS" "$work/SHA256SUMS"
  archive="$work/$release_archive"
fi

expected_hash=$(awk -v name="$release_archive" '$2 == name { print $1 }' "$work/SHA256SUMS")
[ -n "$expected_hash" ] && [ "$(printf '%s\n' "$expected_hash" | wc -l | tr -d ' ')" -eq 1 ] || fail checksum
actual_hash=$(shasum -a 256 "$archive" | awk '{print $1}')
[ "$actual_hash" = "$expected_hash" ] || fail checksum

ditto -x -k "$archive" "$work/unpacked"
app_candidates=("$work/unpacked"/*.app)
[ "${#app_candidates[@]}" -eq 1 ] && [ -d "${app_candidates[0]}" ] || fail bundle
source_app="${app_candidates[0]}"
source_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$source_app/Contents/Info.plist" 2>/dev/null || true)
source_executable=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$source_app/Contents/Info.plist" 2>/dev/null || true)
[ "$source_id" = 'local.codexreset.desktop' ] && [ -n "$source_executable" ] && [ -f "$source_app/Contents/MacOS/$source_executable" ] || fail bundle
codesign --verify --deep --strict "$source_app" || fail bundle
binary_description=$(/usr/bin/file -b "$source_app/Contents/MacOS/$source_executable")
case "$binary_description" in
  *"$(uname -m)"*) ;;
  *) fail arch ;;
esac

mkdir -p "$install_root"
if [ -L "$target" ]; then fail identity; fi
if [ -e "$target" ]; then
  target_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$target/Contents/Info.plist" 2>/dev/null || true)
  target_executable=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$target/Contents/Info.plist" 2>/dev/null || true)
  [ "$target_id" = 'local.codexreset.desktop' ] && [ -f "$target/Contents/MacOS/$target_executable" ] || fail identity
fi

legacy_paths=("$install_root/Codex Jet.app" "$install_root/Codex Reset.app")
for candidate in "${legacy_paths[@]}"; do
  if [ -e "$candidate" ] && [ ! -L "$candidate" ] && [ -d "$candidate" ]; then
    candidate_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$candidate/Contents/Info.plist" 2>/dev/null || true)
    candidate_executable=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$candidate/Contents/Info.plist" 2>/dev/null || true)
    if [ "$candidate_id" = 'local.codexreset.desktop' ] && [ -n "$candidate_executable" ] && [ -f "$candidate/Contents/MacOS/$candidate_executable" ]; then
      if lsof -t "$candidate/Contents/MacOS/$candidate_executable" >/dev/null 2>&1; then fail running; fi
      originals+=("$candidate")
    fi
  fi
done
if [ -e "$target" ]; then
  target_executable=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$target/Contents/Info.plist")
  if lsof -t "$target/Contents/MacOS/$target_executable" >/dev/null 2>&1; then fail running; fi
  originals+=("$target")
fi

staging=$(mktemp -d "$install_root/.agent-hourglass-stage.XXXXXX")
ditto "$source_app" "$staging/new.app"
codesign --verify --deep --strict "$staging/new.app" || fail bundle
for i in "${!originals[@]}"; do
  staged_path="$staging/previous-$i.app"
  moved_originals+=("${originals[$i]}")
  moved_paths+=("$staged_path")
  mv "${originals[$i]}" "$staged_path"
done
mv "$staging/new.app" "$target"
new_target_moved=1
installed_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$target/Contents/Info.plist")
[ "$installed_id" = 'local.codexreset.desktop' ] || fail bundle
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$target/Contents/Info.plist")
committed=1
msg installed "$version" "$target"
if [ "$launch" -eq 1 ]; then open "$target"; fi
