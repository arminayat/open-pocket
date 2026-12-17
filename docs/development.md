# iPhone development

For installation without Xcode, use the [TestFlight setup guide](../README.md#set-up-your-iphone). For the SwiftUI app and audio driver, see [building on Mac](../mac/README.md#build-and-run).

## Build a development client

Use a Mac with full Xcode, CocoaPods, npm and Node 22.13 or later. [The pinned Node version](../.nvmrc) is recommended. You need an Apple development team that can sign the app with Hotspot Configuration and iCloud Documents. Enable Developer Mode on a connected iPhone for hardware testing.

```sh
git clone https://github.com/arminayat/open-pocket.git
cd open-pocket
npm ci
```

Before generating the native project, check **expo.ios** in [app.json](../app.json). The checked-in team and identifiers belong to the published app. For your own team, choose your own `appleTeamId` and unique `bundleIdentifier`. Register the App ID, enable Hotspot Configuration and iCloud Documents, and associate the corresponding `iCloud.<bundleIdentifier>` container. Refresh your development profile. The [iCloud plugin](../plugins/with-icloud.js) generates the entitlements from the bundle ID. A separate container won’t sync with the public Mac beta.

```sh
export LANG=en_US.UTF-8
npx expo prebuild --platform ios --no-install
npm run ios:pods
npm run ios:device
```

Select your connected phone. If signing fails, open the workspace in the generated `ios/` directory, check the app target’s **Signing & Capabilities** and verify that the team, profile and container match. Keep permanent native configuration in the [Expo plugins](../plugins) or app configuration. The generated project is ignored by Git.

For JavaScript changes, run `npm start` and open the installed development client. Expo Go lacks the Bluetooth and custom native modules. Repeat the prebuild, Pods and device steps after changing native dependencies, modules or plugins. No application server, shared API key or database migration is required.

## Local checks

Run these from the repository root. See [package.json](../package.json) for the individual commands.

```sh
npm run check
npm run doctor
npm run export:ios
npm run test:wifi-native
npm run test:chatgpt-native
npm run test:transcription-native
npm run test:icloud-native
```

The first command runs TypeScript, lint, Node tests and Expo dependency alignment. The Swift checks cover the stream decoder, OAuth callback relay, ID-token verification, upload handling and iCloud policies. They use synthetic inputs. An exported JavaScript bundle doesn’t establish that a signed device build works.

## What to verify on hardware

1. **Connection.** Follow [iPhone setup](../README.md#set-up-your-iphone). Verify the recorder accepts the key, lists files and reconnects with saved credentials offline. Try denied permissions, a competing Bluetooth connection and a cancelled sign-in.
2. **Transfers.** Download a short recording, disconnect and play the local copy. Interrupt a transfer and verify no partial file appears. The [Wi-Fi module](../modules/pocket-wifi) needs a development entry point. Grant Local Network and hotspot access, keep the app open and compare the SHA-256 of both exported MP3s. Bluetooth and Wi-Fi copies are stored separately.
3. **Optional providers.** Use authorized test audio and an account approved for any charges. Verify sign-in, model selection, transcription, summary generation and cancellation separately. Test automatic processing with a small known queue. Review [provider research](research/transcription-providers.md) and current provider terms before using real content.
4. **iCloud.** Use signed builds with the same container and Apple Account. Enable sync on two iPhones, add a note and confirm playback and text on the second device. Edit offline on both, reconnect and check that both revisions remain. Test disabling sync, storage errors and account changes. A successful local check doesn’t confirm delivery to another device.

## Implementation notes

- **Authentication.** Pocket OAuth uses a temporary loopback callback at `http://127.0.0.1:<port>/callback`. The app retains a candidate device credential until the recorder verifies it. A Pocket personal API key is used for account lookup. The recorder receives the device key. Firmware and account differences can affect verification.
- **ChatGPT.** The [local-app sign-in flow](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) uses dynamic registration, PKCE, the loopback callback and native ID-token verification. Session credentials live in device-only Keychain. Saved registrations can be reused after sign-out.
- **Transcription.** The [upload module](../modules/pocket-transcription) streams audio from disk. If a completed transcript fails to save locally, copy the text or use **Save transcript** before closing the app. A save-only retry doesn’t upload the file again.
- **iCloud.** The [native module](../modules/pocket-icloud) coordinates reads and writes. The [archive format](../src/lib/icloud/archive.ts) groups recordings by day, then by time and optional AI title. Each folder contains `audio.mp3`, `recording.json` and available `transcript-<revision>`, `summary-<revision>` and `note-<revision>` files. JSON carries import data. TXT and Markdown files are readable exports. Audio identity comes from the checksum. Renaming a folder doesn’t create a new recording.
- **Privacy.** Keep device keys, tokens and recordings out of logs. Review any exported report before sharing. See the [privacy notice](privacy.md).

## Releases

Maintainers should follow [iPhone TestFlight submission](testflight.md) and [Mac release instructions](mac-release.md). The upload commands contact App Store Connect. They are separate from local build and test commands.

## Historical validation

These results describe earlier builds. Rerun the relevant checks for the commit you plan to ship.

- **22 October 2026** — On a physical iPhone with Pocket firmware 1.8, Pocket OAuth, account-derived key acceptance, device information and listing recordings worked.
- **23 October 2026** — TypeScript, lint, 144 Node tests, the iOS bundle export and 60 synthetic native iCloud checks passed. The iCloud bridge typechecked and CocoaPods registered the module. Full builds had previously stalled at Xcode compiler discovery. Expo dependency mismatches and npm audit findings were recorded at the time. See the [release log](testflight.md) for subsequent signed builds.
