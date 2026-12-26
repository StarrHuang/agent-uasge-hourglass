#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
archive=${1:-"$root/dist/AgentUasgeHourglass-macOS-universal.zip"}
[ "$(uname -s)" = Darwin ] || { echo 'Installer integration tests require macOS.' >&2; exit 1; }
[ -f "$archive" ] || { echo "Archive not found: $archive" >&2; exit 1; }
work=$(mktemp -d "${TMPDIR:-/tmp}/agent-hourglass-installer-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
ditto -x -k "$archive" "$work/fixture.noindex"
source_app="$work/fixture.noindex/Agent uasge Hourglass.app"

mkdir -p "$work/migration"
for name in \
  'Codex Jet.app' \
  'CodexJet.app' \
  'Codex Reset.app' \
  'CodexReset.app' \
  'Agent Hourglass.app' \
  'AgentHourglass.app' \
  'Agent 沙漏-Usage & reset bar.app'; do
  ditto "$source_app" "$work/migration/$name"
done
"$root/scripts/install.sh" --archive "$archive" --destination "$work/migration" --no-launch
[ -d "$work/migration/Agent uasge Hourglass.app" ]
for name in \
  'Codex Jet.app' \
  'CodexJet.app' \
  'Codex Reset.app' \
  'CodexReset.app' \
  'Agent Hourglass.app' \
  'AgentHourglass.app' \
  'Agent 沙漏-Usage & reset bar.app'; do
  [ ! -e "$work/migration/$name" ] || { echo "Legacy app was not migrated: $name" >&2; exit 1; }
done

# Exercise default selection with two isolated Applications folders.
system_apps="$work/system/Applications"
fixture_home="$work/user"
user_apps="$fixture_home/Applications"
mkdir -p "$system_apps" "$user_apps"
sed "s|^system_apps='/Applications'$|system_apps='$system_apps'|" "$root/scripts/install.sh" > "$work/install.sh"
chmod +x "$work/install.sh"
default_install() {
  HOME="$fixture_home" CODEXRESET_INSTALL_DIR='' "$work/install.sh" --archive "$archive" --no-launch
}
ditto "$source_app" "$system_apps/Renamed build.app"
# A system reader can still hold the previous executable without running it.
exec 8<"$system_apps/Renamed build.app/Contents/MacOS/CodexReset"
default_install
exec 8<&-
[ -d "$system_apps/Agent uasge Hourglass.app" ] && [ ! -e "$system_apps/Renamed build.app" ]
[ ! -e "$user_apps/Agent uasge Hourglass.app" ]
ditto "$source_app" "$user_apps/Codex Reset 2.app"
mkdir "$user_apps/Unrelated.app"
default_install
[ -d "$system_apps/Agent uasge Hourglass.app" ] && [ ! -e "$user_apps/Codex Reset 2.app" ]
[ -d "$user_apps/Unrelated.app" ]
ditto "$source_app" "$user_apps/Rollback fixture.app"
HOME="$fixture_home" "$work/install.sh" --archive "$archive" --destination "$work/isolated" --no-launch
[ -d "$user_apps/Rollback fixture.app" ] && [ -d "$system_apps/Agent uasge Hourglass.app" ]
/usr/bin/shlock -p "$$" -f "$system_apps/.agent-hourglass-install.lock"
if default_install; then echo "Concurrent installation was not rejected." >&2; exit 1; fi
[ -d "$user_apps/Rollback fixture.app" ]
rm "$system_apps/.agent-hourglass-install.lock"

mkdir -p "$work/failbin" "$work/rollback"
for name in 'Codex Jet.app' 'Agent 沙漏-Usage & reset bar.app'; do
  ditto "$source_app" "$work/rollback/$name"
done
cat >"$work/failbin/mv" <<'SH'
#!/bin/bash
case "$1" in */new.app) exit 81 ;; esac
exec /bin/mv "$@"
SH
chmod +x "$work/failbin/mv"
if PATH="$work/failbin:$PATH" "$root/scripts/install.sh" --archive "$archive" --destination "$work/rollback" --no-launch; then
  echo 'Installer accepted an injected move failure.' >&2
  exit 1
fi
[ ! -e "$work/rollback/Agent uasge Hourglass.app" ]
[ -d "$work/rollback/Codex Jet.app" ] && [ -d "$work/rollback/Agent 沙漏-Usage & reset bar.app" ] || {
  echo 'Installer did not restore the original app bundles after a failed move.' >&2
  exit 1
}

if PATH="$work/failbin:$PATH" default_install; then
  echo 'Default installer accepted an injected move failure.' >&2; exit 1
fi
[ -d "$user_apps/Rollback fixture.app" ] && [ -d "$system_apps/Agent uasge Hourglass.app" ]
mkdir -p "$work/fail-ditto-bin" "$work/preexisting/Agent uasge Hourglass.app"
ditto "$source_app" "$work/preexisting/Agent uasge Hourglass.app"
printf 'preexisting installation\n' >"$work/preexisting/Agent uasge Hourglass.app/preserve-me.txt"
cat >"$work/fail-ditto-bin/ditto" <<'SH'
#!/bin/bash
for last; do :; done
case "$last" in */new.app) exit 82 ;; esac
exec /usr/bin/ditto "$@"
SH
chmod +x "$work/fail-ditto-bin/ditto"
if PATH="$work/fail-ditto-bin:$PATH" "$root/scripts/install.sh" --archive "$archive" --destination "$work/preexisting" --no-launch; then
  echo 'Installer accepted an injected staging-copy failure.' >&2
  exit 1
fi
[ -f "$work/preexisting/Agent uasge Hourglass.app/preserve-me.txt" ] || {
  echo 'Installer removed the existing target before backing it up.' >&2
  exit 1
}

mkdir -p "$work/foreign/Agent uasge Hourglass.app"
printf 'unrelated directory\n' >"$work/foreign/Agent uasge Hourglass.app/keep.txt"
if "$root/scripts/install.sh" --archive "$archive" --destination "$work/foreign" --no-launch; then
  echo 'Installer replaced an unrelated target directory.' >&2
  exit 1
fi
[ -f "$work/foreign/Agent uasge Hourglass.app/keep.txt" ] && [ ! -e "$work/foreign/Agent uasge Hourglass.app/Contents" ] || {
  echo 'Installer modified or nested content in an unrelated target directory.' >&2
  exit 1
}

mkdir -p "$work/tampered"
cp "$archive" "$work/tampered/AgentUasgeHourglass-macOS-universal.zip"
cp "$(dirname "$archive")/SHA256SUMS" "$work/tampered/SHA256SUMS"
python3 - "$work/tampered/AgentUasgeHourglass-macOS-universal.zip" <<'PYTHON'
from pathlib import Path
import sys
p = Path(sys.argv[1])
b = bytearray(p.read_bytes())
b[-1] ^= 1
p.write_bytes(b)
PYTHON
if "$root/scripts/install.sh" --archive "$work/tampered/AgentUasgeHourglass-macOS-universal.zip" --destination "$work/rejected" --no-launch; then
  echo 'Installer accepted an archive with a bad checksum.' >&2
  exit 1
fi
[ ! -e "$work/rejected/Agent uasge Hourglass.app" ]

for language in en zh ja ko; do
  destination="$work/locale-$language"
  CODEXRESET_LANGUAGE="$language" "$root/scripts/install.sh" --archive "$archive" --destination "$destination" --no-launch >"$work/$language.out"
  case "$language" in
    en) expected='Installed Agent uasge Hourglass' ;;
    zh) expected='已安装 Agent uasge Hourglass' ;;
    ja) expected='Agent uasge Hourglass' ;;
    ko) expected='Agent uasge Hourglass' ;;
  esac
  grep -F "$expected" "$work/$language.out" >/dev/null
  if CODEXRESET_LANGUAGE="$language" "$root/scripts/install.sh" --invalid >"$work/$language-usage.out" 2>&1; then
    echo "Installer accepted an invalid option for locale $language." >&2
    exit 1
  fi
  case "$language" in
    en) usage_expected='Usage:' ;;
    zh) usage_expected='用法：' ;;
    ja) usage_expected='使い方:' ;;
    ko) usage_expected='사용법:' ;;
  esac
  grep -F "$usage_expected" "$work/$language-usage.out" >/dev/null
done
echo 'Installer checksum and legacy app migration checks passed.'
