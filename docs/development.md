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
npm run test:recorder-native
npm run test:export-native
bash mac/Tests/run.sh
```

The first command runs TypeScript, lint, Node tests and Expo dependency alignment. The Swift checks cover the stream decoder, OAuth callback relay, ID-token verification, upload handling, iCloud policies, the background recorder service and exported notes. The last command [checks the Mac app](../mac/README.md#checks-without-a-pocket), which shares some of that code, so run it after changing either side. All of them use synthetic inputs and a simulated Pocket. An exported JavaScript bundle doesn’t establish that a signed device build works.

## What to verify on hardware

1. **Connection.** Follow [iPhone setup](../README.md#set-up-your-iphone). Setup finds the Pocket by itself and opens **Recordings** once it’s connected. Verify the recorder accepts the key, lists files and reconnects with saved credentials offline. Open the app while it is fetching a recording in the background: it should go on, not start again. Try denied permissions, Bluetooth switched off, a competing Bluetooth connection and a cancelled sign-in.
2. **Transfers.** Download a short recording, disconnect and play the local copy. Interrupt a transfer and verify no partial file appears. Start a recording during a transfer. The [Wi-Fi module](../modules/pocket-wifi) needs a development entry point. Grant Local Network and hotspot access, keep the app open and compare the SHA-256 of both exported MP3s. Bluetooth and Wi-Fi copies are stored separately.
3. **Without the app.** Close the app, record something and check that it arrives. Do the same after iOS has ended the app and after a restart of the phone. Start and stop the Pocket with the control, Siri, Shortcuts and an Apple Watch, with the app closed and with the Pocket out of reach. A second start must never stop a running recording.
4. **Sharing the Pocket.** Turn on **Share Pocket with my Mac** and leave the app: the Mac should get the Pocket within about 15 seconds. Check that dictation on the Mac is never interrupted, and that a recording arrives once. Then the way back to the iPhone: quit the Mac app, leave Open Pocket on the iPhone, make a recording, and look half an hour later whether it arrived, without opening the app before. Repeat both with the vendor's app open on the same iPhone, and after closing it. Then the Mac [may have to wait](../modules/pocket-recorder/README.md#rules-worth-keeping) until Open Pocket was opened and left once more.
5. **Deleting.** Delete a test recording and check that it disappears from the recorder at the next connection, and from a second device. Only use recordings nobody needs: this can’t be undone.
6. **Optional providers.** Use authorized test audio and an account approved for any charges. Verify sign-in, model selection, transcription, summary generation and cancellation separately. Test automatic processing with a small known queue. Review [provider research](research/transcription-providers.md) and current provider terms before using real content.
7. **iCloud.** Use signed builds with the same container and Apple Account. Enable sync on two devices, one of them a Mac, add a note and confirm playback and text on the second device. Edit offline on both, reconnect and check that both revisions remain. Test disabling sync, storage errors and account changes. A successful local check doesn’t confirm delivery to another device.
8. **Dictation on the Mac.** Do it with Hex connected directly, then with another app and its hotkey. The Mac’s own checks use stand-ins for all of this.
   - **Sound:** dictate with the Mac’s speakers as the output, then with Bluetooth headphones, and right after the Mac woke up. Every press must end in text. Start with Hex closed and talk at once: no word may be missing.
   - **Quick presses:** press twice quickly while the Pocket is idle, then while it records, and watch its light. Others report [the battery level and a pause](agents/03-architecture-and-tools.md#the-recorder), so **Save a thought** can’t work as built. Then turn on **Send it, too**, dictate, and press once more when the recording has ended. Find out how long the Pocket’s messages take (`log show --info --last 10m --predicate 'subsystem == "com.nestorcodecrafters.openpocket.mac"'` has “pressed again after … s” and “two presses within … s”), and that it never begins a reset. The limits are `sendsWithin` and `thoughtWithin` in [`DictationController`](../mac/Sources/OpenPocket/Dictation/DictationController.swift).
   - **Trouble:** press Escape in the middle, quit Hex, switch Bluetooth off, press while a recording is being fetched. Each time a message has to say what happened, and **Copy the text** has to bring back what was said.
   - **Types into:** choose an app, bring another one to the front, dictate and send.

## Implementation notes

- **Authentication.** Pocket OAuth uses a temporary loopback callback at `http://127.0.0.1:<port>/callback`. The app retains a candidate device credential until the recorder verifies it. A Pocket personal API key is used for account lookup. The recorder receives the device key. Firmware and account differences can affect verification.
- **ChatGPT.** The [local-app sign-in flow](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) uses dynamic registration, PKCE, the loopback callback and native ID-token verification. Session credentials live in device-only Keychain. Saved registrations can be reused after sign-out.
- **Transcription.** The [upload module](../modules/pocket-transcription) streams audio from disk. If a completed transcript fails to save locally, copy the text or use **Save transcript** before closing the app. A save-only retry doesn’t upload the file again.
- **iCloud.** The [native module](../modules/pocket-icloud) coordinates reads and writes. [The library format](library-format.md) describes the files and the rules that both apps follow.
- **Background.** iOS starts the app for a Bluetooth event without running JavaScript. The [recorder module](../modules/pocket-recorder) therefore connects and downloads in Swift, and the app takes the finished files over when it opens. While the app is open, react-native-ble-plx holds the connection.
- **Controls, Siri and Shortcuts.** [`plugins/with-controls.js`](../plugins/with-controls.js) adds the extension target. App Intents have to be compiled into the app target, too.
- **Privacy.** Keep device keys, tokens and recordings out of logs. Review any exported report before sharing. See the [privacy notice](privacy.md).

## Releases

Maintainers should follow [iPhone TestFlight submission](testflight.md) and [Mac release instructions](mac-release.md). The upload commands contact App Store Connect. They are separate from local build and test commands.

## Historical validation

These results describe earlier builds. Rerun the relevant checks for the commit you plan to ship.

- **22 October 2026** — On a physical iPhone with Pocket firmware 1.8, Pocket OAuth, account-derived key acceptance, device information and listing recordings worked.
- **23 October 2026** — TypeScript, lint, 144 Node tests, the iOS bundle export and 60 synthetic native iCloud checks passed. The iCloud bridge typechecked and CocoaPods registered the module. Full builds had previously stalled at Xcode compiler discovery. Expo dependency mismatches and npm audit findings were recorded at the time. See the [release log](testflight.md) for subsequent signed builds.
