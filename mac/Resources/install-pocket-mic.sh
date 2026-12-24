#!/bin/bash
# TestFlight users run this signed app resource themselves, outside the sandbox.
# No downloads, no password on stdin. The native authorization dialog is the only prompt.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
source_driver="$(cd "$(dirname "$0")" && pwd -P)/Pocket Mic.driver"
installed="/Library/Audio/Plug-Ins/HAL/Pocket Mic.driver"

ready() {
    [[ -x "$installed/Contents/MacOS/PocketMic" && ! -L "$installed" ]] || return 1
    local result
    result=$(system_profiler SPAudioDataType -json | osascript -l JavaScript -e '
        ObjC.import("Foundation")
        const data = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile
        const report = JSON.parse(ObjC.unwrap($.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding)))
        report.SPAudioDataType.some(group => (group._items || []).some(device =>
            device._name === "Pocket Mic" && device.coreaudio_device_input > 0 && device.coreaudio_device_output > 0))
    ') || return 1
    [[ "$result" == true ]]
}

if ready; then
    echo "Pocket Mic is ready for input and output. No changes needed."
    exit 0
fi
if [[ "${1:-}" == --check ]]; then
    echo "Pocket Mic is not ready. See the step Install Pocket Mic in the setup of Open Pocket." >&2
    exit 1
fi
[[ $# == 0 ]] || exit 2
[[ -x "$source_driver/Contents/MacOS/PocketMic" ]] || { echo "Pocket Mic is missing from this app. Reinstall Open Pocket from TestFlight." >&2; exit 1; }

# Stage outside HAL. Verify the copy before touching the destination, keep any prior
# driver or Finder alias as a backup, and leave unrelated files alone.
install=$(cat <<'INSTALL'
set -eu
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
base=/Library/Audio/Plug-Ins
dest="$base/HAL/Pocket Mic.driver"
test -d "$base/HAL" && test ! -L "$base/HAL" || exit 1
stage=$(mktemp -d "$base/.PocketMic.XXXXXXXX")
# Only discard staging files when there is no backup to preserve.
trap 'if [ ! -e "$stage/previous" ]; then rm -rf "$stage"; fi' EXIT
copy="$stage/Pocket Mic.driver"
cp -RP "$1" "$copy"
test -d "$copy" && test -z "$(find "$copy" -type l -print -quit)" || exit 1
chown -R root:wheel "$copy"
chmod -R go-w "$copy"
codesign --verify --strict -R='anchor apple generic and identifier "io.github.heypocket.PocketMic"' "$copy"
codesign -dv "$copy" 2>&1 | grep -qx 'TeamIdentifier=G6WL4CPNV3' || { echo "Unexpected Pocket Mic signing team." >&2; exit 1; }
if [ -L "$dest" ]; then
    echo "A symbolic link already exists at $dest. Nothing was replaced." >&2
    exit 1
elif [ -e "$dest" ]; then
    if [ -d "$dest" ]; then
        codesign --verify -R='identifier "io.github.heypocket.PocketMic"' "$dest"
    elif [ ! -f "$dest" ] || [ "$(file -b "$dest")" != "MacOS Alias file" ]; then
        echo "Unexpected file at $dest. Nothing was replaced." >&2
        exit 1
    fi
    mv "$dest" "$stage/previous"
    echo "Previous item saved at $stage/previous"
fi
if ! mv "$copy" "$dest"; then
    if [ -e "$stage/previous" ]; then mv "$stage/previous" "$dest"; fi
    exit 1
fi
killall coreaudiod
INSTALL
)
echo "Approve Pocket Mic installation in the macOS dialog. Audio will pause briefly."
osascript - "$source_driver" "$install" <<'APPLESCRIPT'
on run argv
    set commandText to "/bin/sh -c " & quoted form of (item 2 of argv) & " sh " & quoted form of (item 1 of argv)
    do shell script commandText with administrator privileges with prompt "Install Pocket Mic for Open Pocket and briefly restart Mac audio."
end run
APPLESCRIPT

for attempt in {1..10}; do
    sleep 1
    if ready; then
        echo "Pocket Mic is ready for input and output. Return to Open Pocket."
        exit 0
    fi
done
echo "The driver was copied but Core Audio has not loaded Pocket Mic. Check System Settings → Sound → Input before retrying." >&2
exit 1
