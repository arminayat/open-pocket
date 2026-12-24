# Releasing Open Pocket for Mac

For maintainers. The Mac app ships two ways, from the same code:

| | TestFlight | Notarized download |
| --- | --- | --- |
| Script | [`mac/testflight.sh`](../mac/testflight.sh) | [`mac/release.sh`](../mac/release.sh) |
| Bundle ID | `com.nestorcodecrafters.openpocket` (shared with the iPhone app) | `com.nestorcodecrafters.openpocket.mac` |
| App Sandbox | On (TestFlight requires it) | Off |
| Pocket Mic | [One Terminal command, or a prompt for a coding agent](../mac/README.md#install-pocket-mic), then approve the macOS dialog | Installed by the app with an administrator prompt |
| Shell-command gestures | Not offered | Yes |
| Run a Shortcut | `shortcuts://run-shortcut` (opens Shortcuts) | `/usr/bin/shortcuts run` |
| Hex's folder | Read through a read-only sandbox exception | Read directly |
| Pocket key | The app's Keychain item, shared through iCloud Keychain | Shared with the `pocket` CLI |
| Recordings | The library in iCloud Drive, shared with the iPhone | A library of its own on this Mac |

Both build for Apple silicon and Intel and need macOS 14. Both use only the account Xcode is signed
in to: no app-specific password, API key or notarytool profile. SwiftPM makes no Xcode archive, so
[`mac/xcode-export.sh`](../mac/xcode-export.sh) wraps the signed app in a minimal `.xcarchive` and
lets `xcodebuild -exportArchive` sign and upload it. The variant is the `APP_STORE` compilation
condition (`Distribution.appStore` in code), set by `APP_STORE=1 mac/build-app.sh`. Both build
`Open Pocket.app` (the executable inside is still `OpenPocket`).

## Entitlements

[`mac/OpenPocket-AppStore.entitlements`](../mac/OpenPocket-AppStore.entitlements), for TestFlight:

| Entitlement | For |
| --- | --- |
| App Sandbox, Bluetooth | The App Store, the recorder |
| iCloud container `iCloud.com.nestorcodecrafters.openpocket`, `CloudDocuments`, `Production` | The library in iCloud Drive |
| Network client | Sign in to Pocket, and Hex's local API |
| Network server | The browser's sign-in answer and the address for Claude, ChatGPT and other assistants, both on `127.0.0.1` |
| Read-only exception for `Application Support/hex/` | Hex's `local-api.json`, and whether a dictated text has arrived before Return is pressed |
| User-selected files, app-scoped bookmarks | The folder a person chooses for exported notes, also after a restart |
| Calendars | Reminders. The sandbox has no entitlement of its own for them |

The Developer ID build has only the last one ([`mac/OpenPocket.entitlements`](../mac/OpenPocket.entitlements)),
because the hardened runtime asks for it too.

The iCloud ones are restricted: a locally built TestFlight variant has no embedded profile and is
killed at launch (exit 137), so only an install from TestFlight runs it. Try the screens locally with
the ad-hoc build and `--recordings-folder` instead ([mac/README.md](../mac/README.md)). The other
entitlements need no new profile.

[library-format.md](library-format.md) describes what the app reads and writes in iCloud Drive. The
only requests that leave the Mac go to Pocket's sign-in and account services; iCloud Drive does the
transfers.

The iPhone app has its own script and notes ([testflight.md](testflight.md)).

## One-time setup

1. Xcode signed in to an Apple Account on team G6WL4CPNV3 (Nestor Code Crafters) that may make
   distribution certificates (Admin or Account Holder): Xcode › Settings › Accounts. The TestFlight
   export makes its cloud-managed Apple Distribution and Mac Installer certificates and the Mac App
   Store profile itself; it needs an Apple Development certificate in the keychain to sign the
   archive first.
2. For the notarized download, a **Developer ID Application** certificate for the team with its
   private key in your login keychain (only the Account Holder can make one).

## TestFlight

1. Run the [checks](../mac/README.md#checks-without-a-pocket), set `CFBundleShortVersionString` in
   [`mac/Info.plist`](../mac/Info.plist) if it changes, and commit.
2. Run `mac/testflight.sh`. It takes the current UTC time as the build number, builds the sandboxed
   variant, and uploads the `.pkg`. `--check` exports `Open Pocket.pkg` into
   `mac/build/testflight/export` without uploading, also from a dirty tree.
3. Wait for Apple's processing, then set What to Test. The internal group **Me** has it right away.
   For everyone else, continue with
   [Give it to external testers](testflight.md#give-it-to-external-testers); the description and the
   review notes are the same as the iPhone's. `ITSAppUsesNonExemptEncryption` is false, so there is
   no export compliance question.

### What to test, build with the new dictation

For the internal group. The text for external testers is below; add the dictation lines to it.

> Dictation from the ground up. Hex sometimes heard only silence because macOS had stopped our sound. That is fixed, and new things came with it.
> - Dictate as before, a few times, also right after your Mac woke up. Every press should end in text. Talk right away, even when Hex is closed.
> - On the Dictate page: Connect Hex directly. Then no hotkey is pressed and your Mac's microphone stays as it is.
> - Your Pocket's button, Send it, too: press once more right after the end, and Return follows. Does your Pocket take two quick presses?
> - Save a thought: press twice quickly, talk after the tick, press. It should appear under Recordings with its text.
> - Types into: choose one app, bring another one to the front, and dictate.
> - If something isn't typed, a notification says why. Try Copy the text there.
> - Recent dictations and Copy last dictation are gone, because Hex has both.
> Don't press three times in a row and hold: that resets a Pocket.

### What to test, first build with the shared library

> Mac beta. You need an activated Pocket recorder. Open Pocket on iPhone is optional. If you have it, update it first: the older version can bring deleted recordings back.
> - Recordings now come straight from your Pocket. Open Recordings and click Get them. They're in iCloud Drive, so your iPhone has them too.
> - Click Record, say something, click Stop. Check that your Pocket really starts and stops, and that the recording arrives.
> - Turn on Transcribe with Hex at the top of Recordings. Hex has to be running. Every recording gets a transcript.
> - In a transcript, click a line to hear it, double-click it to correct it, click Speaker 1 to name them, and try Fix a word.
> - Search for something you said.
> - Settings, Claude and ChatGPT: turn it on, click Add to Claude, then ask Claude what you talked about this week.
> - Settings, Export: write your recordings into Obsidian or any folder. Click a to-do in a summary to add it to Reminders.
> - Delete a test recording you don't need. It should also disappear from your other devices and, at the next connection, from your Pocket. This can't be undone.
> - Dictate as before. New recordings should never get in the way of it. Also press the Pocket's button while a recording is arriving.
> Tell us if a recording doesn't arrive, arrives twice or has gaps, or if your Pocket drops the connection. Please don't include private recordings or your Pocket key.

## Notarized download

1. Set `CFBundleShortVersionString` in [`mac/Info.plist`](../mac/Info.plist). Bump Pocket Mic's
   own version in [`driver/Info.plist`](../driver/Info.plist) when the driver changed. Setup and
   Settings show the installed version, but the app doesn't yet offer an update when the bundled
   one is newer, so people with an older driver have to press Reinstall under Settings › Pocket Mic.
2. Commit. Both scripts refuse a dirty working tree, so every build matches a commit.
3. Run `mac/release.sh`. It writes `mac/build/release/OpenPocket-<version>.zip` (holding
   `Open Pocket.app`) and its `.sha256`.
   Notarization usually takes a minute or two; the script waits up to 30. It's a zip, not a disk
   image, because `xcodebuild` notarizes apps only and Gatekeeper rejects a disk image that isn't
   notarized itself; the zipped app carries its stapled ticket.
4. Tag the commit the zip was built from (`mac-v<version>-<build>`) and attach the zip and its
   `.sha256` to a GitHub Release (`gh release create <tag> <zip> <sha256>`).

`mac/release.sh --check` does everything except notarization. Its app is blocked by Gatekeeper on
other Macs.

The published download is still
[`mac-v0.1.0-202611221029`](https://github.com/arminayat/open-pocket/releases/tag/mac-v0.1.0-202611221029)
(tag on `9abd388`, notarized and stapled). It has none of the changes since then.

## TestFlight builds

All are version 0.1.0.

| Build | From | What changed | Beta users |
| --- | --- | --- | --- |
| 202611202203 | | First build | Approved 2026-11-22 |
| 202611221026 | | New name, reads the iPhone's iCloud library | Not submitted |
| 202612071201 | `6bff2e8` | Setup with the key copied from the iPhone | **Rejected** |
| 202612071517 | `0a7b549` | Pocket Mic loads without a restart | Not submitted |
| 202612091944 | `df9b2f1` | Reconnects after a login the recorder ignored | Not submitted |
| 202612171654, 202612171721 | the second from `8041d88` | Pocket Mic through an agent prompt or one Terminal command | Not submitted |
| 202612180912 | `f7da27a` | Finds the Accessibility permission in the sandbox | Not submitted |
| 202612180951 | `9f97cad` | Setup without an iPhone, key through iCloud Keychain | Not submitted |
| 202612181008 to 202612181221, seven builds | `6a4be93` to `f3b8dfa` | Hex for dictation and transcripts, setup step by step with drawings, gesture presets and actions per app, hand-off to the iPhone, battery warnings, the menu | Not submitted |
| 202612232005 | `883a848` | Local times instead of UTC, opens the connection like the vendor's app. A second start could stop a recording | Not submitted |
| 202612232013 | `51a5ef1` | Never starts the Pocket twice | **Approved 2026-12-23, current** |
| 202612241022 | `3669692` | Gets recordings from the Pocket into one library shared with the iPhone; record from the app; search, corrections, speaker names, export, Reminders, Claude and ChatGPT. Gestures leave the person's recording alone | Not submitted, internal only until it was tried with a real Pocket |
| 202612241436 | `9ecb438` | Dictation reliable: no lost first words, what wasn't typed is kept. Send and save a thought with the Pocket's button, one chosen app for the text, connect Hex directly | Not submitted, internal only until it was tried with a real Pocket |
| 202612241529 | `7e76419` | Without Recent dictations and Copy last dictation, which belong to the dictation app. Reads only Hex's folder | Not submitted, internal only until it was tried with a real Pocket |

What was seen working on installed TestFlight builds: Accessibility in the sandbox (202612180912),
Hex set up from Open Pocket and a Pocket dictation through it (202612181207), and Pocket Mic loaded
with `sudo killall coreaudiod` within about 2 seconds, without a restart. On one Mac Finder had left
an alias instead of the driver in the HAL folder;
[copying the bundle](../mac/README.md#repair-pocket-mic) fixed it.

**Every build up to 202612241022 can type nothing at all:** the log of 202612181221 shows macOS stopping the
player an instant after it started (24 December), because the Mac's speakers run at another rate than Pocket
Mic. The new player was tried on that Mac with a computer voice, from the local build and from a sandboxed
copy with the hardened runtime: everything arrived. No Pocket and no dictation app took part.

## Not yet verified

- **With a real Pocket:** whether the connection now stays open for longer than the 30 to 40 seconds
  seen on 2026-12-09, downloading on the Mac, starting and stopping from the app, deleting on the
  recorder, pairing a reset Pocket, release on lock and reconnect on unlock, and battery warnings. Also
  dictation with the new player, sending with one more press, thoughts, and what happens when something
  isn't typed ([what to try](development.md#what-to-verify-on-hardware)).
- **In a TestFlight install:** Sign in to Pocket, posting media keys and an app's hotkey (Hex needs
  none), the shared library in the real iCloud container with an iPhone on the other side, exported
  notes and Reminders with the real macOS prompts, and adding Open Pocket to the installed Claude and
  ChatGPT apps. The same code was checked in the sandbox under another bundle ID, with sample
  recordings and local clients.
- **In the notarized build:** installing Pocket Mic (AppleScript with administrator privileges under
  the hardened runtime), hotkeys and Bluetooth on another Mac.

## When it fails

- **No Developer ID Application / Apple Development certificate**: setup steps 1 and 2.
- **The export or upload failed**: Xcode isn't signed in to the team. The script's `export.log` and
  the `.xcdistributionlogs` folder it names (in `$TMPDIR`) have the details.
- **Notarization failed**: the script prints `xcodebuild -exportNotarizedApp`'s answer.
- **Recordings asks to sign in, or says iCloud Drive isn't available** (TestFlight): the Mac isn't
  signed in to iCloud with iCloud Drive on, or the app isn't allowed to use iCloud Drive.
- **x86_64 deprecation warning**: expected with Xcode 27; the binary still targets macOS 14.
