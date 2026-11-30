#!/bin/bash
set -euo pipefail
project_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$project_root"
archive='AgentUasgeHourglass-macOS-universal.zip'
version=$(tr -d '\n' < VERSION)
sha=$(awk -v name="$archive" '$2 == name { print $1 }' dist/SHA256SUMS)
[ "$(awk -v name="$archive" '$2 == name { count++ } END { print count+0 }' dist/SHA256SUMS)" -eq 1 ] || {
  echo "dist/SHA256SUMS must contain exactly one entry for $archive." >&2
  exit 1
}
[ "${#sha}" -eq 64 ] || { echo 'Release SHA-256 is invalid.' >&2; exit 1; }
case "$sha" in *[!0-9a-fA-F]*) echo 'Release SHA-256 is invalid.' >&2; exit 1 ;; esac
sed -e "s/RELEASE_VERSION/$version/g" -e "s/RELEASE_SHA256/$sha/g" packaging/homebrew/agent-uasge-hourglass.rb.template
