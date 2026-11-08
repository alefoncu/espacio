#!/bin/zsh
set -eu
cd "${0:A:h:h}"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/espacio-touchbar-checks.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
xcrun swiftc -swift-version 6 -parse-as-library \
    Sources/StorageAutopilot/NativeTouchBar.swift scripts/check-touchbar.swift \
    -o "$scratch/check-touchbar"
"$scratch/check-touchbar"
