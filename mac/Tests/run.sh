#!/bin/bash
# Builds the app's code with its checks and runs them, or only the parts named. Nothing here needs a Pocket, Hex or the internet.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/checks-cache
# Everything but the app's own entry point; `-L` follows the folders shared with the iPhone app.
sources=()
while IFS= read -r file; do sources+=("$file"); done < <(find -L Sources/OpenPocket -name '*.swift' ! -name OpenPocketApp.swift)
xcrun swiftc -parse-as-library -module-name OpenPocket -target "$(uname -m)-apple-macosx14.0" -j6 -module-cache-path build/checks-cache \
  "${sources[@]}" ../modules/pocket-recorder/tests/FakePocket.swift Tests/*.swift -lsqlite3 -o build/checks
build/checks "$@"
