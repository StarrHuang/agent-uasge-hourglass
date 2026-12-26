#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
export CODEXRESET_LANGUAGE=zh-Hans
swift build
bin=$(swift build --show-bin-path)
output=$(mktemp -d "${TMPDIR:-/tmp}/hourglass-tests.XXXXXX")
for suite in rhythm antigravity claude-subscription; do
    swiftc -parse-as-library -I "$bin/Modules" "tools/test-$suite.swift" "$bin"/ResetCore.build/*.swift.o -o "$output/$suite"
    "$output/$suite"
done
set --
for object in "$bin"/ResetApp.build/*.swift.o; do
    case "$object" in */Launch.swift.o) ;; *) set -- "$@" "$object" ;; esac
done
swiftc -parse-as-library -I "$bin/Modules" tools/test-evening.swift "$@" "$bin"/ResetCore.build/*.swift.o -o "$output/evening"
for language in zh-Hans en ja ko; do
    CODEXRESET_LANGUAGE="$language" "$output/evening"
done
swiftc -parse-as-library -I "$bin/Modules" tools/test-gemini.swift "$@" "$bin"/ResetCore.build/*.swift.o -o "$output/gemini"
"$output/gemini"
