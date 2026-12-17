#!/bin/bash
# Exercise the installer against an isolated HAL tree with a real, signed TestFlight
# driver. No root privileges, Core Audio restart, or access to the actual HAL folder.
set -euo pipefail
cd "$(dirname "$0")/.."
driver="${1:-/Applications/Open Pocket.app/Contents/Resources/Pocket Mic.driver}"
[[ -x "$driver/Contents/MacOS/PocketMic" && $EUID -ne 0 ]] || { echo "Run as a regular user with a TestFlight Pocket Mic.driver." >&2; exit 1; }
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
base="$fixture/Audio Plug-Ins"
mkdir -p "$base/HAL"
target="$base/HAL/Pocket Mic.driver"
script=Resources/install-pocket-mic.sh
bash -n "$script"
sed -n '/^on run argv/,/^end run/p' "$script" | osacompile -o "$fixture/auth.scpt" -

# Extract the exact payload passed to /bin/sh. Keep the signature checks, replace
# only the system destination and the two operations requiring administrator rights.
sed -n '/^install=$(cat /,/^INSTALL$/p' "$script" | sed '1d;$d' | sed \
    -e 's|^base=/Library/Audio/Plug-Ins$|base=$2|' \
    -e 's|^chown -R root:wheel .*|:|' \
    -e 's|^killall coreaudiod$|touch "$base/reloaded"|' > "$fixture/install"
grep -qx 'base=\$2' "$fixture/install"
if grep -Eq '/Library/|killall|chown|sudo|osascript' "$fixture/install"; then exit 1; fi
install_copy() { /bin/sh "$fixture/install" "$1" "$base"; }

# A fresh install, then replacement of an existing copy.
install_copy "$driver"
test -f "$base/reloaded"
diff -qr "$driver" "$target"
install_copy "$driver"
diff -qr "$driver" "$target"

# Reproduce the Finder alias without using Finder or a real user's files.
rm -r "$target"
xcrun swift - "$driver" "$target" <<'SWIFT'
import Foundation
let source = URL(fileURLWithPath: CommandLine.arguments[1])
let alias = URL(fileURLWithPath: CommandLine.arguments[2])
let bookmark = try source.bookmarkData(options: .suitableForBookmarkFile)
try URL.writeBookmarkData(bookmark, to: alias)
SWIFT
test "$(file -b "$target")" = 'MacOS Alias file'
install_copy "$driver"
diff -qr "$driver" "$target"
find "$base" -type f -name previous | grep -q previous

rm "$base/reloaded"
cp -R "$driver" "$fixture/bad.driver"
echo "modified" >> "$fixture/bad.driver/Contents/MacOS/PocketMic"
if install_copy "$fixture/bad.driver" 2>/dev/null; then exit 1; fi
diff -qr "$driver" "$target"
rm -r "$target"
echo untouched > "$target"
if install_copy "$driver" 2>/dev/null; then exit 1; fi
grep -qx untouched "$target"
mv "$target" "$base/original"
ln -s "$base/original" "$target"
if install_copy "$driver" 2>/dev/null; then exit 1; fi
test -L "$target"
grep -qx untouched "$base/original"
test ! -e "$base/reloaded"
echo "Pocket Mic install, replacement, Finder alias and refusal checks passed."
