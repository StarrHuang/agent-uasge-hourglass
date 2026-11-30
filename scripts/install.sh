#!/bin/bash
# Install/update the public release without requiring a repository clone.
set -euo pipefail

repo='StarrHuang/agent-uasge-hourglass'
release_archive='AgentUasgeHourglass-macOS-universal.zip'
app_name='Agent uasge Hourglass'
bundle_id='local.codexreset.desktop'
install_root="${CODEXRESET_INSTALL_DIR:-$HOME/Applications}"
archive=''
launch=1
language="${CODEXRESET_LANGUAGE:-${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}}"
language="${language%%.*}"
case "$language" in zh|zh-*|zh_*) language=zh ;; ja|ja-*|ja_*) language=ja ;; ko|ko-*|ko_*) language=ko ;; *) language=en ;; esac
message() {
  case "$language:$1" in
    en:usage) printf 'Usage: %s [--archive release.zip] [--destination directory] [--no-launch]\n' "$0" ;;
    zh:usage) printf '用法：%s [--archive release.zip] [--destination directory] [--no-launch]\n' "$0" ;;
    ja:usage) printf '使い方: %s [--archive release.zip] [--destination directory] [--no-launch]\n' "$0" ;;
    ko:usage) printf '사용법: %s [--archive release.zip] [--destination directory] [--no-launch]\n' "$0" ;;
    en:platform) printf 'This installer supports macOS only.' ;;
    zh:platform) printf '此安装程序仅支持 macOS。' ;;
    ja:platform) printf 'このインストーラーは macOS のみ対応しています。' ;;
    ko:platform) printf '이 설치 프로그램은 macOS만 지원합니다.' ;;
    en:version) printf 'macOS 14 or later is required.' ;;
    zh:version) printf '需要 macOS 14 或更新版本。' ;;
    ja:version) printf 'macOS 14 以降が必要です。' ;;
    ko:version) printf 'macOS 14 이상이 필요합니다.' ;;
    en:archive) printf 'The release archive was not found.' ;;
    zh:archive) printf '未找到发布安装包。' ;;
    ja:archive) printf 'リリースのインストーラーが見つかりません。' ;;
    ko:archive) printf '릴리스 설치 파일을 찾을 수 없습니다.' ;;
    en:checksum) printf 'The release checksum is missing, invalid, ambiguous, or does not match.' ;;
    zh:checksum) printf '发布校验和缺失、无效、有歧义或不匹配。' ;;
    ja:checksum) printf 'リリースのチェックサムがないか、無効、重複、または不一致です。' ;;
    ko:checksum) printf '릴리스 체크섬이 없거나, 잘못되었거나, 모호하거나, 일치하지 않습니다.' ;;
    en:bundle) printf 'The archive must contain one ad-hoc signed Agent uasge Hourglass app with the expected identity.' ;;
    zh:bundle) printf '安装包必须包含一个身份符合预期且使用 ad-hoc 签名的 Agent uasge Hourglass 应用。' ;;
    ja:bundle) printf 'アーカイブには、識別情報と ad-hoc 署名が正しい Agent uasge Hourglass アプリが1つ必要です。' ;;
    ko:bundle) printf '아카이브에는 식별 정보와 ad-hoc 서명이 올바른 Agent uasge Hourglass 앱 하나가 있어야 합니다.' ;;
    en:arch) printf 'The release does not support this Mac CPU architecture.' ;;
    zh:arch) printf '发布包不支持本机 CPU 架构。' ;;
    ja:arch) printf 'このリリースはこの Mac の CPU アーキテクチャに対応していません。' ;;
    ko:arch) printf '이 릴리스는 이 Mac의 CPU 아키텍처를 지원하지 않습니다.' ;;
    en:identity) printf 'Refusing to replace an app at the target path because its identity is not recognized.' ;;
    zh:identity) printf '目标路径已有身份不匹配的应用，已拒绝覆盖。' ;;
    ja:identity) printf '保存先に識別情報が一致しないアプリがあるため、上書きを拒否しました。' ;;
    ko:identity) printf '대상 경로의 앱 식별 정보가 일치하지 않아 덮어쓰기를 거부했습니다.' ;;
    en:running) printf 'Quit Agent uasge Hourglass from the menu bar before installing or updating.' ;;
    zh:running) printf '安装或更新前，请先从菜单栏退出 Agent uasge Hourglass。' ;;
    ja:running) printf 'インストールまたは更新の前に、メニューバーから Agent uasge Hourglass を終了してください。' ;;
    ko:running) printf '설치 또는 업데이트하기 전에 메뉴 막대에서 Agent uasge Hourglass를 종료하세요.' ;;
    en:installed) printf 'Installed Agent uasge Hourglass %s: %s\n' "$2" "$3" ;;
    zh:installed) printf '已安装 Agent uasge Hourglass %s：%s\n' "$2" "$3" ;;
    ja:installed) printf 'Agent uasge Hourglass %s をインストールしました: %s\n' "$2" "$3" ;;
    ko:installed) printf 'Agent uasge Hourglass %s 설치 완료: %s\n' "$2" "$3" ;;
  esac
}
usage() { message usage; }
while [ "$#" -gt 0 ]; do
  case "$1" in
    --archive) [ "$#" -ge 2 ] || { usage >&2; exit 2; }; archive="$2"; shift 2 ;;
    --destination) [ "$#" -ge 2 ] || { usage >&2; exit 2; }; install_root="$2"; shift 2 ;;
    --no-launch) launch=0; shift ;;
    *) usage >&2; exit 2 ;;
  esac
done
fail() { message "$1" >&2; printf '\n' >&2; exit 1; }
[ "$(uname -s)" = Darwin ] || fail platform
mac_version=$(sw_vers -productVersion)
[ "${mac_version%%.*}" -ge 14 ] || fail version

work=$(mktemp -d "${TMPDIR:-/tmp}/agent-hourglass-install.XXXXXX")
staging=''
committed=0
new_target_installed=0
preserve_staging=0
moved_originals=()
moved_paths=()
target="$install_root/$app_name.app"
cleanup() {
  if [ "$committed" -eq 0 ] && [ -n "$staging" ]; then
    if [ "$new_target_installed" -eq 1 ] && [ -e "$target" ]; then
      if ! mv "$target" "$staging/failed-install.app"; then preserve_staging=1; fi
    fi
    for i in "${!moved_originals[@]}"; do
      if [ -e "${moved_paths[$i]}" ] && [ ! -e "${moved_originals[$i]}" ]; then
        if ! mv "${moved_paths[$i]}" "${moved_originals[$i]}"; then preserve_staging=1; fi
      elif [ -e "${moved_paths[$i]}" ]; then
        preserve_staging=1
      fi
    done
  fi
  if [ -n "$staging" ] && [ "$preserve_staging" -eq 0 ]; then rm -rf "$staging"; fi
  rm -rf "$work"
}
trap cleanup EXIT

if [ -z "$archive" ]; then
  release_url="https://github.com/$repo/releases/latest/download"
  archive="$work/$release_archive"
  curl --fail --location --silent --show-error --proto '=https' --tlsv1.2 --output "$archive" "$release_url/$release_archive"
  curl --fail --location --silent --show-error --proto '=https' --tlsv1.2 --output "$work/SHA256SUMS" "$release_url/SHA256SUMS"
else
  [ -f "$archive" ] || fail archive
  source_dir=$(cd "$(dirname "$archive")" && pwd)
  cp "$archive" "$work/$release_archive"
  cp "$source_dir/SHA256SUMS" "$work/SHA256SUMS"
  archive="$work/$release_archive"
fi

expected_hash=$(awk -v name="$release_archive" '$2 == name { print $1 }' "$work/SHA256SUMS")
[ "$(awk -v name="$release_archive" '$2 == name { count++ } END { print count+0 }' "$work/SHA256SUMS")" -eq 1 ] || fail checksum
[ "${#expected_hash}" -eq 64 ] || fail checksum
case "$expected_hash" in *[!0-9a-fA-F]*) fail checksum ;; esac
actual_hash=$(shasum -a 256 "$archive" | awk '{print $1}')
[ "$actual_hash" = "$expected_hash" ] || fail checksum

ditto -x -k "$archive" "$work/unpacked"
app_candidates=("$work/unpacked"/*.app)
[ "${#app_candidates[@]}" -eq 1 ] && [ -d "${app_candidates[0]}" ] || fail bundle
source_app="${app_candidates[0]}"
plist="$source_app/Contents/Info.plist"
source_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist" 2>/dev/null || true)
source_name=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleName' "$plist" 2>/dev/null || true)
source_display_name=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$plist" 2>/dev/null || true)
source_executable=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$plist" 2>/dev/null || true)
[ "$source_id" = "$bundle_id" ] && [ "$source_name" = "$app_name" ] && [ "$source_display_name" = "$app_name" ] && [ "$source_executable" = 'CodexReset' ] && [ -f "$source_app/Contents/MacOS/CodexReset" ] || fail bundle
codesign --verify --deep --strict "$source_app" || fail bundle
signature_details=$(codesign -dv --verbose=2 "$source_app" 2>&1)
printf '%s\n' "$signature_details" | grep -Fx 'Signature=adhoc' >/dev/null || fail bundle
binary_description=$(/usr/bin/file -b "$source_app/Contents/MacOS/CodexReset")
case "$binary_description" in *"$(uname -m)"*) ;; *) fail arch ;; esac

mkdir -p "$install_root"
[ ! -L "$target" ] || fail identity
if [ -e "$target" ]; then
  target_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$target/Contents/Info.plist" 2>/dev/null || true)
  target_executable=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$target/Contents/Info.plist" 2>/dev/null || true)
  [ "$target_id" = "$bundle_id" ] && [ -n "$target_executable" ] && [ -f "$target/Contents/MacOS/$target_executable" ] || fail identity
fi

legacy_paths=(
  "$install_root/Codex Jet.app"
  "$install_root/CodexJet.app"
  "$install_root/Codex Reset.app"
  "$install_root/CodexReset.app"
  "$install_root/Agent Hourglass.app"
  "$install_root/AgentHourglass.app"
  "$install_root/Agent 沙漏-Usage & reset bar.app"
)
originals=()
for candidate in "${legacy_paths[@]}" "$target"; do
  [ -e "$candidate" ] || continue
  [ ! -L "$candidate" ] && [ -d "$candidate" ] || continue
  candidate_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$candidate/Contents/Info.plist" 2>/dev/null || true)
  candidate_executable=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$candidate/Contents/Info.plist" 2>/dev/null || true)
  if [ "$candidate_id" = "$bundle_id" ] && [ -n "$candidate_executable" ] && [ -f "$candidate/Contents/MacOS/$candidate_executable" ]; then
    lsof -t "$candidate/Contents/MacOS/$candidate_executable" >/dev/null 2>&1 && fail running
    originals+=("$candidate")
  fi
done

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
new_target_installed=1
installed_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$target/Contents/Info.plist")
installed_name=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleName' "$target/Contents/Info.plist")
[ "$installed_id" = "$bundle_id" ] && [ "$installed_name" = "$app_name" ] || fail bundle
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$target/Contents/Info.plist")
committed=1
message installed "$version" "$target"
[ "$launch" -eq 0 ] || open "$target"
