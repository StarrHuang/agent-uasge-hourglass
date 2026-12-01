#!/bin/bash
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_root"

swift build --target ResetCore
bin_path="$(swift build --show-bin-path)"
scratch_dir="$(mktemp -d)"
trap 'rm -rf "$scratch_dir"' EXIT

swiftc \
  -parse-as-library \
  -I "$bin_path/Modules" \
  "$repo_root/tools/test-auto-redeem.swift" \
  "$bin_path"/ResetCore.build/*.o \
  -o "$scratch_dir/test-auto-redeem"

"$scratch_dir/test-auto-redeem"
