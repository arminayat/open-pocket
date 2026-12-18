# Releasing Open Pocket for Mac

For maintainers. The Mac app ships two ways, from the same code:

| | TestFlight | Notarized download |
| --- | --- | --- |
| Script | [`mac/testflight.sh`](../mac/testflight.sh) | [`mac/release.sh`](../mac/release.sh) |
| Bundle ID | `com.nestorcodecrafters.openpocket` (shared with the iPhone app) | `com.nestorcodecrafters.openpocket.mac` |
| App Sandbox | On (TestFlight requires it) | Off |
| Pocket Mic | [Copy a local-agent prompt or Terminal command](../mac/README.md#install-pocket-mic), then approve the macOS dialog | Installed by the app with an administrator prompt |
| Shell-command gestures | Not offered | Yes |
| Run a Shortcut | `shortcuts://run-shortcut` (opens Shortcuts) | `/usr/bin/shortcuts run` |
| OpenWhispr history | Read through a read-only sandbox exception | Read directly |
| Pocket key | The app's own Keychain item (enter it once) | Shared with the `pocket` CLI |
| Recordings | Read only from the iPhone app's iCloud container | Not available (no container); the screen says so |

Both build for Apple silicon and Intel and need macOS 14. Both use only the account Xcode is signed
in to: no app-specific password, API key or notarytool profile. SwiftPM makes no Xcode archive, so
[`mac/xcode-export.sh`](../mac/xcode-export.sh) wraps the signed app in a minimal `.xcarchive` and
lets `xcodebuild -exportArchive` sign and upload it. The variant is the `APP_STORE` compilation
condition (`Distribution.appStore` in code), set by `APP_STORE=1 mac/build-app.sh`; the sandbox
and iCloud entitlements are in [`mac/OpenPocket-AppStore.entitlements`](../mac/OpenPocket-AppStore.entitlements).
Both build `Open Pocket.app` (the executable inside is still `OpenPocket`).

The TestFlight variant claims the iPhone App ID's iCloud container for Recordings:
`icloud-container-identifiers` and `ubiquity-container-identifiers` =
`iCloud.com.nestorcodecrafters.openpocket`, `icloud-services` = `CloudDocuments`, and
`icloud-container-environment` = `Production`. The App ID had the container already, so the Mac Team
Store profile Xcode made on 2026-11-20 (it allows `icloud-services` `*` and both environments)
authorizes them without a new profile, and Xcode's export would set `Production` by itself. These are
restricted entitlements: a locally built TestFlight variant (Apple Development, no embedded profile)
is killed at launch (exit 137; the same binary without the iCloud keys runs), so only a TestFlight
install runs it. Try the screen locally with the ad-hoc build and `--recordings-folder` instead
([mac/README.md](../mac/README.md)).

Since 202612180951 (2026-12-18) the TestFlight entitlements also include
`com.apple.security.network.client` for Sign in to Pocket, the account lookup and Hex's local API, and
`com.apple.security.network.server` for the one-time `127.0.0.1` listener that receives the browser's
sign-in callback. They aren't restricted: the export and upload accepted them with the existing
profile. Since 202612181008 a read-only exception also covers `~/Library/Application Support/hex/`
(Hex's history and `local-api.json`). Beta App Review hasn't seen any of them yet.

What the Mac reads, all inside the container's `Documents/` and only after Recordings first opens:
folder names (for titles), each `recording.json` (date, recorder timestamp, duration, size, audio
checksum), `transcript-`, `summary-` and `note-<sha256>.json` (text, AI title, update time,
provider and model, note revision), and `audio.mp3` when the person presses play (downloaded by
iCloud, checked against the checksum on the Mac, played in place). It ignores the `.txt`/`.md`
copies and anything else. It writes nothing there and copies nothing out; it makes no network
requests of its own, and iCloud Drive does the transfers.

The iPhone app has its own TestFlight script and notes ([testflight.md](testflight.md)).

## One-time setup

1. Xcode signed in to an Apple Account on team G6WL4CPNV3 (Nestor Code Crafters) that may make
   distribution certificates (Admin or Account Holder): Xcode › Settings › Accounts. The TestFlight
   export makes its cloud-managed Apple Distribution and Mac Installer certificates and the Mac App
   Store profile itself; it needs an Apple Development certificate in the keychain to sign the
   archive first.
2. For the notarized download, a **Developer ID Application** certificate for the team with its
   private key in your login keychain (only the Account Holder can make one).
3. For TestFlight, the App Store Connect app "Open Pocket Beta" needs the **macOS** platform
   (open the app and use **Add Platform** if it only has iOS).

## TestFlight

1. Set `CFBundleShortVersionString` in [`mac/Info.plist`](../mac/Info.plist) and commit.
2. Run `mac/testflight.sh`. It takes the current UTC time as the build number, builds the sandboxed
   variant, and uploads the `.pkg`. `--check` exports `Open Pocket.pkg` into
   `mac/build/testflight/export` without uploading.
3. In App Store Connect, wait for processing, then add the build to a test group. Internal testers
   get it right away; an external group's first build of each version waits for Beta App Review.
   `ITSAppUsesNonExemptEncryption` is false, so no export compliance question.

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
   notarized itself (`spctl` said "Unnotarized Developer ID" for one on 2026-11-20); the zipped app
   carries its stapled ticket.
4. Tag the commit the zip was built from (`mac-v<version>-<build>`) and attach the zip and its
   `.sha256` to a GitHub Release (`gh release create <tag> <zip> <sha256>`). The repository is public
   since 2026-11-22.

`mac/release.sh --check` does everything except notarization. Its app is blocked by Gatekeeper on
other Macs.

## Status

2026-11-20: `mac/testflight.sh` uploaded **OpenPocket 0.1.0 (202611202203)** for macOS to the App
Store Connect app (`Uploaded OpenPocket`, `EXPORT SUCCEEDED`; the only warnings were missing dSYMs,
which don't block processing). On 2026-11-21 App Store Connect showed it processed and
**Ready to Submit**, in the internal group "Me" only (1 invite, no installs). Later that day it was added to
the external group "Beta users" (public link https://testflight.apple.com/join/qkq1GB2v) and
submitted for Beta App Review; status **Waiting for Review**. Nobody had installed or tried it before
submission (see Not yet verified). Its What to Test text and the Mac paragraph of the shared review
notes are below. The app record lists only an iOS App
Store version; TestFlight shows a macOS builds tab, so uploads work without a macOS App Store version. `mac/release.sh` made a
notarized 0.1.0 zip (build 202611202205) that Gatekeeper accepts; it was never published (superseded below).

2026-11-22: the app is named **Open Pocket** (bundle `Open Pocket.app`), and the
TestFlight variant reads Recordings from iCloud. `mac/testflight.sh --check` first built it and exported
`Open Pocket.pkg` with automatic signing (`EXPORT SUCCEEDED`; Xcode printed `Exported OpenPocket`,
named after the archive). The app inside is signed Apple Distribution with the existing Mac Team
Store profile and carries the iCloud entitlements above plus `application-identifier` and
`team-identifier`; no new profile was made. Then `mac/testflight.sh` uploaded **0.1.0 (202611221026)**
(`Upload succeeded`, `EXPORT SUCCEEDED`). Apple processed it; it is in the internal group "Me" only
(external state Ready for Beta Submission), deliberately not in Beta users until the maintainer has
tried it. Its What to Test and the shared review notes' Mac paragraph are the copy below (set through
the App Store Connect API and read back). The earlier 202611202203 was **Approved** and is in Beta
users. `mac/release.sh` built, notarized and stapled **0.1.0 (202611221029)** (`spctl`: Notarized
Developer ID; checked again from the unzipped app), published as the GitHub Release
[`mac-v0.1.0-202611221029`](https://github.com/arminayat/open-pocket/releases/tag/mac-v0.1.0-202611221029)
(tag on `9abd388`; SHA-256 `507da6a7…f951fe2e2`; the public download returned 200).

2026-12-07: from `main` at `6bff2e8` (iPhone-first Setup: TestFlight QR code, Paste key from the
iPhone's copied key), `mac/testflight.sh` uploaded **0.1.0 (202612071201)** (`Uploaded Open Pocket`).
Apple processed it (VALID, no encryption). Through the App Store Connect API its What to Test was set to
the copy below, it was added to **Beta users** and submitted for Beta App Review: **Waiting for Beta
Review** at the last check that day. The shared review notes' Mac paragraph now says the key is copied
from Open Pocket on iPhone and pasted once (read back). 202611221026 stays in the internal group only.
No new notarized zip was made; the GitHub Release is still 202611221029, without the new Setup.

2026-12-07, later: from `main` at `0a7b549` (Pocket Mic loaded with `sudo killall coreaudiod`
instead of a restart), `mac/testflight.sh` uploaded **0.1.0 (202612071517)** (`Uploaded OpenPocket`,
`EXPORT SUCCEEDED`). Apple processed it (VALID, no encryption); the internal group "Me" has every
build, so it is in testing there. Through the API its What to Test was set to the copy below, the
review notes' Mac paragraph names the Terminal command (both read back), and it was added to
**Beta users**. Submitting it for Beta App Review was refused with `ANOTHER_BUILD_IN_REVIEW` while
202612071201 was still Waiting for Beta Review, so it is submitted once that review ends; Beta users
get it only after approval.

2026-12-09: from `main` at `df9b2f1` (silent-login reconnect after 6 s, "Pocket isn't answering"
status, commands written to `001120a2` with response like the vendor app), `mac/testflight.sh`
uploaded **0.1.0 (202612091944)**. Apple processed it (VALID). Through the API its What to Test was set
to the connection-fix text (read back) and it was added to **Beta users**; the internal group "Me" has
it. Its Beta App Review submission was refused with `ANOTHER_BUILD_IN_REVIEW` (202612071201 still In
Beta Review), so 202612071517 and this build still wait to be submitted. Not verified: the build with
a real Pocket.

2026-12-18: from branch `fix/mac-accessibility-sandbox` at `f7da27a` (Accessibility checked with the
post-event permission, which works in the sandbox, so Setup's step ticks), `mac/testflight.sh` uploaded
**0.1.0 (202612180912)** (`Uploaded Open Pocket`). Installed from TestFlight on a second Mac
(macOS 27) the same day, the maintainer reported Accessibility working (the Setup step ticks).

2026-12-18: from `9f97cad` (Mac Setup without an iPhone: Sign in to Pocket, Pair a reset Pocket or paste
a key; the accepted key shared through iCloud Keychain; network client/server entitlements),
`mac/testflight.sh` uploaded **0.1.0 (202612180951)**, and iOS build **0.1.0 (9)** (reads and shares
that key) was uploaded with `npm run ios:testflight` (`ARCHIVE SUCCEEDED`, `Upload succeeded`). The
iPhone archive's application identifier is `G6WL4CPNV3.com.nestorcodecrafters.openpocket`, the
access group both apps use. Not yet verified: Pocket sign-in in the browser, pairing a reset Pocket,
and the key reaching another Mac or the iPhone through iCloud Keychain.

2026-12-18: from `6a4be93` (Hex as a dictation app through its local API, Hex history, read-only
access to Hex's folder), `mac/testflight.sh` uploaded **0.1.0 (202612181008)**. Not yet verified: a
Pocket dictation into Hex from the installed build.

2026-12-18: from `0f761f7` (Transcribe with Hex in Recordings), `mac/testflight.sh` uploaded
**0.1.0 (202612181030)**. Not yet verified: transcribing a real iCloud recording from the installed,
sandboxed build.

2026-12-18: on the second Mac, 202612181030 kept showing "Open Hex" with Hex running: in the sandbox
`homeDirectoryForCurrentUser` is the app's container, so `local-api.json` was looked up there. From
`68c29c0` (real home folder via `getpwuid`; a sandboxed ad-hoc probe then read Hex's status),
`mac/testflight.sh` uploaded **0.1.0 (202612181106)**.

2026-12-18: from `main` at `2772797` (the step-by-step setup with drawings in front of the sign-in,
pairing and iCloud Keychain key flow; mic switch-back; gesture presets, per-app actions and feedback;
Release Pocket for iPhone and release on lock; battery notifications; the right-click menu),
`mac/testflight.sh` uploaded **0.1.0 (202612181132)** (`Uploaded Open Pocket`) from a clean worktree.
Apple processed it (VALID) and it is in testing in the internal group "Me". Through the API its What to
Test was set to the copy below and the shared review notes were replaced with the copy below; the
iPhone part now says the key is also kept in iCloud Keychain (both read back). It wasn't added to
Beta users or submitted for Beta App Review, because none of its features have been tried with a real
Pocket yet; neither were the other 2026-12-18 builds, so Beta users still has 202612091944. It was built before `68c29c0`, so it
still looks for Hex inside the container.

2026-12-18: the second Mac on 202612181132 was stuck on the wizard's Dictation app step with Hex
"Not ready yet". With `68c29c0` rebased onto `8eb8ec6` (as `f0db15e`; a sandboxed ad-hoc probe read
Hex's status again), `mac/testflight.sh` uploaded **0.1.0 (202612181156)**, the first build with both
the step-by-step setup and the real home folder. On the second Mac it found Hex (the step moved to
"Turn it on in Hex"), but the click failed with "Hex didn't accept the request": the lab switch was
sent as JSON `true`, and Hex's `settings-set` takes a string (HTTP 400 `invalid-control-command`,
reproduced with an unknown key so no Hex setting changed). From `05aff9c` (value `"on"`),
`mac/testflight.sh` uploaded **0.1.0 (202612181207)**. On the second Mac, Turn it on in Hex then
showed "Hex is ready" and the wizard's Dictation app step completed, and a Pocket dictation went
through Hex (its text appeared in Recent dictations). From `99c6847` (Dictate's Hex card describes the
local API instead of the unused hotkey and switch-back), `mac/testflight.sh` uploaded
**0.1.0 (202612181214)**.

2026-12-18: from `f3b8dfa` (setup asks for the dictation app before Accessibility; with Hex,
Accessibility is optional, for gesture actions that press keys, with Skip), `mac/testflight.sh`
uploaded **0.1.0 (202612181221)**. Checked in `--snapshot` renders with and without Hex; not yet
checked on the installed build.

### TestFlight copy

The copy below went into use with 202612181132, the first build with the step-by-step setup (drawings, Sign in to Pocket first), microphone switch-back settings, gesture presets and per-app actions, gesture feedback, Release Pocket for iPhone, and low-battery notifications. Earlier builds instructed testers to drag the driver. See [Pocket Mic recovery](../mac/README.md#repair-pocket-mic).

On 17 December 2026, a Mac running build 202612091944 had a 792-byte Finder alias in HAL after a restart. Copying the signed bundle from the installed app in Terminal and reloading Core Audio restored the two-channel 48 kHz input. The live app marked step 4 (Pocket Mic) complete. This verified driver detection only.

The earlier copy went into use with build 202612071517. 202612071201 had the Pocket Mic bullet "Install Pocket Mic: press
Show Pocket Mic in Finder, drag it into the HAL folder that opens (Finder asks for your password),
then restart your Mac." 202611221026 also had the first bullet "In Setup, allow Bluetooth, connect
your Pocket, and enter its key." and lacked "and Open Pocket on your iPhone" and the pasted-key
report; 202611202203 also lacked the Recordings line and used the old name.

What to Test:

> Mac beta. You need an activated Pocket recorder. Open Pocket on iPhone is optional.
> - New: setup runs on the Mac in five steps, one screen each. Sign in to Pocket in your browser, connect your Pocket, install Pocket Mic, allow Accessibility and choose your dictation app. Check that each step turns green. Under Other ways to add the key, you can instead pair a reset Pocket or paste the key from Open Pocket on iPhone.
> - Install Pocket Mic: paste the agent prompt into a local agent, or copy the command into Terminal and press Return. Approve the macOS dialog yourself. Audio briefly pauses.
> - Dictate: with the side switch in normal mode, press the side button, speak, press again, and check that your dictation app (for example OpenWhispr, Wispr Flow, Superwhisper or Hex) types the text. Check that your Mac's input returns to your usual mic afterwards (Settings › Microphone). Hex needs no hotkey: click Turn it on in Hex once.
> - Gestures: in call mode, turn gestures on and try 2 taps (play/pause) and 3 taps (next track). New: in Set up actions, add the Presentation remote or Meeting controls preset and try it in Keynote, PowerPoint, Zoom, Teams or Slack. A tick and a short label show what ran.
> - New: right-click the menu-bar icon and choose Release Pocket for iPhone, then reconnect on your iPhone. Lock the Mac and check that your iPhone can connect, and that the Mac reconnects after you unlock. Allow notifications to get low-battery warnings at 20% and 10%.
> - Recordings: with iCloud sync on in Open Pocket on your iPhone (same Apple Account as this Mac), open Recordings and check that your recordings, summaries, transcripts and notes appear and that audio plays (it downloads first). With Hex running, try Transcribe with Hex on one the iPhone hasn't transcribed.
> - Report a sign-in that fails, hotkeys or media keys that don't fire, audio that doesn't reach Pocket Mic, a mic that doesn't switch back, and Bluetooth drops through TestFlight feedback. Don't include private recordings or your Pocket key.

Review notes (appended to the iPhone notes; App Store Connect shares one set per app):

> Mac (macOS build): Open Pocket for Mac also needs a physical, activated Pocket recorder, connected over Bluetooth, and the recorder's key. Setup's first step, Sign in to Pocket, opens Pocket's sign-in page in the browser (OAuth with PKCE; the app receives the result on a temporary 127.0.0.1 address, hence the network server entitlement), then asks Pocket's account service once for the account ID and derives the key; tokens are discarded. The key is kept in the Mac's Keychain once the recorder accepts it, and in iCloud Keychain so the user's iPhone and other Macs get it. The user can instead pair a hardware-reset recorder with a new random key, or paste the key copied from Open Pocket on iPhone (Settings > Open Pocket for Mac). These are the app's only internet requests. With Hex chosen as the dictation app, the app asks the running Hex through Hex's local API on 127.0.0.1 (port and token read from Hex's own folder, hence the read-only exception) to start and stop a dictation, or to transcribe a recording offline; nothing leaves the Mac. Recordings shows, read only, the recordings, transcripts, summaries and notes that Open Pocket on iPhone saved to its iCloud Drive folder when the user turned on iCloud sync there (same Apple Account); iCloud Drive transfers them, and without any it shows a short message. Without the hardware, the reviewer can open the app and inspect the setup steps (Set up later closes them), Dictate, Recordings, Gestures, and Settings. Dictation also needs the user's own dictation app (for example OpenWhispr, Wispr Flow, Superwhisper or Hex) and the bundled Pocket Mic audio driver: because the app is sandboxed, Setup offers a command that the tester or their local agent runs outside the app. It launches the bundled installer, which asks for administrator approval, installs the signed driver and restarts Core Audio. The app checks whether Pocket Mic appears with input and output channels. Accessibility permission is requested only to press the hotkeys and media keys the user configures; the app does not read screen content. Notifications are optional and only warn about the recorder's low battery.

## Not yet verified

- In the TestFlight build: posting the dictation hotkey and media keys from the sandbox (CGEvent
  with Accessibility), switching the default input device, Bluetooth, and a full run of the new Pocket Mic installer
  with macOS authorization on a clean Mac. The sandboxed build launched locally on 2026-11-20. Since the iCloud entitlements it
  only runs from TestFlight. If posting keys turns out to be blocked in the sandbox, dictation can't
  work from TestFlight. The reload itself was checked on 2026-12-07 on macOS 27: Pocket Mic from the
  installed TestFlight build (202611221026, TestFlight-signed), copied into the HAL folder with
  `sudo cp -R`, didn't appear until `sudo killall coreaudiod`, then appeared within about 2 seconds
  (`system_profiler SPAudioDataType`), without a restart.
- Sign in to Pocket against Pocket's live services, in any build: only the helpers and a local
  redirect were checked offline (`mac/Tests/AccountChecks.swift`). In the TestFlight build, whether the
  sandbox lets the loopback listener and the requests through with the network entitlements. Also
  unverified: the step-by-step setup with a real Pocket, release on lock and reconnect on unlock, the
  low-battery notifications, and per-app gestures and presets in the real meeting and slide apps.
- In the notarized build: installing Pocket Mic (AppleScript `do shell script … with administrator
  privileges` under the hardened runtime), Accessibility hotkeys and Bluetooth on another Mac.
- Recordings against the real container. Only the parser was checked, on a synthetic folder
  (`--recordings-test`, plus assertions on which documents win). Untried in a TestFlight install:
  the container lookup and Spotlight's iCloud query inside the sandbox, downloading text and audio
  that isn't on the Mac yet, playback, the signed-out and iCloud-Drive-off messages, and how soon a
  new iPhone recording appears.
- Whether installing the Mac app changes how iCloud Drive shows the folder. The Mac declares no
  `NSUbiquitousContainers`, so the iPhone's name and visibility should stay in charge.

## When it fails

- **No Developer ID Application / Apple Development certificate**: setup steps 1 and 2.
- **The export or upload failed**: Xcode isn't signed in to the team, or (TestFlight) the app has no
  macOS platform yet. The script's `export.log` and the `.xcdistributionlogs` folder it names (in
  `$TMPDIR`) have the details.
- **Notarization failed**: the script prints `xcodebuild -exportNotarizedApp`'s answer.
- **Recordings asks to sign in, or says iCloud Drive isn't available** (TestFlight): the Mac isn't signed in to iCloud with
  iCloud Drive on, or the app isn't allowed to use iCloud Drive. A locally built TestFlight variant
  can't be used to check; it doesn't launch.
- **x86_64 deprecation warning**: expected with Xcode 27; the binary still targets macOS 14.
