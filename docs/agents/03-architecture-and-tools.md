# Architecture and tools

Repository [arminayat/open-pocket](https://github.com/arminayat/open-pocket): public, MIT, branch `main`. No CI, no server, no backend. Releases are made by hand on a Mac.

| Part | Built with |
| --- | --- |
| iPhone app (`src`, `modules`, `plugins`) | Expo 57, React Native 0.86, React 19, TypeScript, Expo Router native tabs, HeroUI Native 1.0.9, Uniwind, react-native-ble-plx, npm. iOS 16.4 or later, portrait, iPhone only. |
| Mac app (`mac`) | Swift 5 language mode, SwiftUI with an AppKit status item, Swift Package Manager and the Command Line Tools, no Xcode project. macOS 14 or later. |
| Pocket Mic (`driver`) | A CoreAudio loopback device in C++ on vendored libASPL. |
| CLI (`cli`) | The earlier Python `pocket` command. |

Swift that both apps need lies once in `modules/*/ios/Shared` and reaches the Mac app through the symlinks in `mac/Sources/OpenPocket/Shared`: the recorder's protocol, exported notes and Reminders, and the iCloud path rules. Everything else that has to match (transcripts, corrections, search, imports, the library's rules) exists in TypeScript and in Swift; each Swift file names its counterpart.

## The recorder

- **One connection, one key.** Commands `APP&…` go to characteristic `001120a2` with response when present, else `001120a3`; replies `MCU&…` arrive on `001120a3`, audio and files on `001120a1`. Subscribe to nothing else: that turned the LED magenta and dropped the link.
- **Login** `SK&<key>`. No answer within 6 seconds means a link gone silent: disconnect and try again, three times on the iPhone. `SK&ERR` is final. The Mac says "Pocket isn't answering" after two silent logins.
- **Opening** like the vendor's app: battery, firmware, `REC&SECEN` (side switch), `T&<UTC time>`, `STE`. Whether this cures the dropped links of 9 December is unproven.
- **Recording:** events `STA&<name>` and `STO`. **A second `STA` stops the recording**, so it is never sent while one may run: the apps ask `STE` first and send `STA` only when the recorder is idle. The Mac gives up after 20 seconds.
- **What the button does by itself** ([Pocket’s staff](https://www.reddit.com/r/heypocketai/comments/1s2uklm/), [Pocket’s forum](https://community.heypocket.com/t/2029); not tried by us): one press starts and stops. Two quick presses show the battery level when idle; while it records they pause it since firmware 1.8, and two more go on. Three and then holding begin a reset, holding for 5 seconds switches it on or off. [pocket-rs](https://github.com/jimmystridh/pocket-rs/blob/main/docs/protocol.md) reports `PAU` and `RESU` as command and event, `STE&2` while paused, no live sound in a pause, and `RT&<name>&<seconds>` after connecting to a Pocket that records. Our apps count a paused Pocket as recording and never say “paused”.
- **Messages** can arrive joined or in parts, and nothing marks an end, so the last one counts after a moment of quiet.
- **Files:** `LIST_DIRS`, `LIST&<date>`, `U&<date>&<name>` to download, `D&<date>&<name>` to delete. A transfer can't be stopped except by closing the link, and there is no resuming. Bluetooth moves about 7 to 17 minutes of audio per minute.
- **Names are UTC**, `YYYYMMDDHHMMSS`, or `PH` with a two-digit year on some firmware. `recordedAt` and `RecorderClock` make local times of them.
- **Firmware 1.8.9 sends the packet that closes each 4096-byte block twice** and counts both. `BlockRepeatFilter` and its Swift twin write it once.
- **Audio:** MPEG-2 Layer III, 16 kHz mono, 32 kbit/s. The loudness of each 36 ms frame can be read from its header, which is how text without times gets them (`src/lib/audio/mp3.ts`, `SpeechFrames.swift`). Live sound may be joined in the middle of a frame, after a transfer for example. Apple's parser takes any bytes there for a frame and stays silent or crashes, so `MP3Decoder` gives it nothing before the first real frame (`SoundFrame`).

Never enable verbose Bluetooth logging: it prints the key.

## iPhone

**Who holds the recorder.** While the app is open, `pocket-context.tsx` through react-native-ble-plx. While it isn't, `RecorderService` in [`modules/pocket-recorder`](../../modules/pocket-recorder/README.md), because iOS starts the app for Bluetooth without running JavaScript. `src/contexts/recorder-service.ts` passes the recorder between them and takes over what arrived. With "Share Pocket with my Mac" the service lets go after each look and returns after about 15 minutes; if the person never decided, sharing is on once a Mac's device note says `usesPocket`. With "Get new recordings" off it leaves the recorder to others.

**Native modules** (`modules/`): `pocket-recorder` (service, reminder, Live Activity, controls, App Intents), `pocket-export` (notes and Reminders), `pocket-icloud` (container access, change events, iCloud Keychain key), `pocket-transcription` (uploads streamed from disk), `pocket-wifi` (hotspot transfer, which has no entry in the UI, OAuth relay on `127.0.0.1`, ChatGPT ID-token check).

**Config plugins** (`plugins/`):
- `with-ble-write-ready` patches MultiplatformBleAdapter so writes without response go out at once. Without it every command after the first hangs. It fails `pod install` when the library's source changes.
- `with-scene-lifecycle` adopts UIScene, without which iOS 27 ends the app at launch. Remove it once Expo does this.
- `with-controls` adds the extension `OpenPocketControls`. App Intents have to be compiled into the app target too, so it adds those files to both.
- `with-icloud`, `with-pocket-wifi`: entitlements, container visibility in Files, hotspot, local network text.

After changing one of them or a module: `npx expo prebuild --platform ios --no-install`, `npm run ios:pods` (needs `LANG=en_US.UTF-8`), and a new build. `ios/` is generated and not tracked. `npx expo install --fix` adds `expo-sharing` and `expo-splash-screen` to the plugins in `app.json`; take them out again, or the automatic splash setup stops.

**Storage.** Keychain, this device only: recorder credential and at most one unverified candidate, ChatGPT accounts, transcription keys, AI keys, iCloud consent. `Documents/`: recordings, transcripts, summaries, notes, deletions, corrections and settings, each index as numbered snapshots. The background service keeps its own copy of the key, readable after the first unlock, and arrived files in Application Support.

**Cloud transcription** (`src/lib/transcription`): OpenAI `gpt-transcribe`, Deepgram `nova-3`, AssemblyAI `universal-3-5-pro`, ElevenLabs `scribe_v3`, Groq `whisper-large-v3-turbo`, or another model from the provider's list. OpenAI returns text without times, so `engine.ts` sends short pieces cut at pauses; that also gets recordings over its 25 MB limit through. Groq stops at 25 MB, the others at 500 MB. Deepgram, AssemblyAI and ElevenLabs tell speakers apart. One operation at a time, only while the app is open. Automatic transcription takes recordings from iCloud only when no other device has or makes the transcript, and only if it was turned on since version 0.1.0 (11), because the question before it says so since then. OpenAI switches off its older speech models on 26 February 2027. See [the comparison](../research/transcription-providers.md).

**AI** (`src/lib/ai`): ChatGPT plan through Sign in with ChatGPT, OpenAI (Responses API, `store: false`), Anthropic Messages, OpenRouter (only routes without retention or training). One request per transcript, up to 400,000 characters. Automatic summaries take recordings from iCloud under the same conditions as automatic transcription. The answer starts with `Title:` and may end with `To-dos:`. Endpoints are allow-listed, redirects refused, answers limited to 2 MB. Claude models that require 30-day retention are kept out of the list by name; look at Anthropic's list of them when a new model comes. Styles are instructions added to the request (`styles.ts`). See [the research](../research/ai-providers.md).

**ChatGPT sign-in** uses the documented flow for open-source local apps (dynamic registration, PKCE, loopback). A hosted or commercial product needs another registration contract.

## The library

[docs/library-format.md](../library-format.md) has the files and rules, including how devices tell each other about deletions, corrections, dictations and who does which job. Both apps implement it: `src/lib/icloud` and `mac/Sources/OpenPocket/Recordings`. On the iPhone sync is off until the person turns it on, and tied to that Apple account. It runs while the app is open: after changes, on iCloud events, and every 25 seconds.

The container is `iCloud.com.nestorcodecrafters.openpocket`. iOS reports it as `/private/var/…` in listings and `/var/…` elsewhere; compare paths with `ICloudPolicy.relative`. The module reports a change only when something really changed, or sync would trigger itself.

## Mac

- **Variants:** `APP_STORE=1 mac/build-app.sh` sets `Distribution.appStore`: sandbox, iPhone bundle ID, shared library, no shell commands, no installer. [Releasing](../mac-release.md) lists entitlements and differences.
- **Home folder:** in the sandbox `homeDirectoryForCurrentUser` is the container. Use `userHome` (from `getpwuid`) for Hex's folder.
- **Sign-in** (`PocketAccount`, `LoopbackCallback`) mirrors `src/lib/account`: only Pocket's two hosts, PKCE, a one-time listener, `get_account_info`, then the key from the account ID. `AppModel.candidate` holds a key until the Pocket accepts it.
- **Keys:** Keychain service `heypocket`, shared with the CLI; the synced copy (`SyncedKey`) needs the shared App ID, so only TestFlight and iPhone builds have it.
- **Hex** (`HexControl`, `HexTranscriber`, `HexQueue`): `local-api.json` in Hex's folder has port and token. `/control` speaks wire version 6; `settings-set` takes every value as a string. Dictation needs Hex's lab `dictation-mic`; a press opens a closed Hex. Stopping a dictation that Hex had ended itself answers `done` with `changed: false`. Transcription sends WAV pieces of up to 30 seconds cut at pauses. A person's click opens Hex when it is closed; the automatic switch only shows "Open Hex", tries a failed recording again after an hour, and leaves to another transcribing device what that one fetched. A new transcript replaces only the version there was when the person asked, and never words with nothing.
- **One `Dictation` per press**, one after another (`DictationController`). `HexDriver` and `HotkeyDriver` tell the app when to listen. It counts as typed, and its recording as clutter, only when the app listened to Pocket Mic, took all of the sound and hadn't stopped before. Otherwise its MP3 stays in memory (the last one, until the app quits) for `HexTranscriber`.
- **Sound into Pocket Mic** (`PocketMicPlayer`, `SoundQueue`, `DeviceOutput`): what is written to it before an app listens is lost, so the sound waits in a queue until `AudioDevices.isInUse`. A plain output unit plays it. `AVAudioEngine` begins on the Mac's speakers, and when those didn't run at 48 kHz macOS stopped it an instant after it was moved to Pocket Mic, without an error: up to build 202612241022 such a dictation typed nothing. A device that takes nothing for a second is started again and goes on where it was.
- **Presses in a row:** within 2 seconds of the end a press sends. Return is pressed once Hex has no pending job and the clipboard changed or its history has a new text, and only while the app that got the text is in front. The recording this press begins is stopped again. Two presses within a second are meant to be a thought (`Recordings/Thoughts.swift`). **That can’t work as built**, because the Pocket keeps two quick presses for itself. In the code Hex is told to type nothing, and the app starts a recording that is fetched and written down however short it is. A thought also begins while dictation is blocked. The recorder names recordings by the second, so it begins 1.1 seconds after the first press. If the link breaks before the recorder answered, one press within a minute counts as the wanted recording (`RecorderState`); the app doesn't start it by itself, because nobody would know that it runs. A dictation of up to 2 seconds that failed shows only on the Dictate page. **Never build on three quick presses:** they begin a reset of the recorder.
- **Other dictation apps** get their hotkey through CGEvent while `InputSwitch` points the Mac's input at Pocket Mic and back. In the sandbox `AXIsProcessTrusted` stays false, so Accessibility is checked with `CGPreflightPostEventAccess`.
- **Downloads** (`PocketDownloads`, `PocketSession`) run only while nobody needs the Pocket. A button press closes the link in the middle of a transfer and starts the dictation; the transfer begins again after some quiet, longer each time. Such a press is heard only once the Pocket answers again, so `RecorderState` holds it back until then, and a notification says when the first words, or all of them, are missing from the typed text. The recording has everything. It lists after every connection and every recording, and tries a deletion again that the recorder didn't do. The first time, the person decides with "Get them".
- **Dictation ends only by the person.** A press that can't be typed, because something isn't ready, goes on as a recording and a notification says so. The only recording the app ends by itself is the one a press for sending began.
- **Gestures:** a port of the Python prototype's detector, with a logistic regression for the tapped side. Actions for the app in front replace general ones. They need a running recording and start one, but never take over or end one the person started, also while the Mac was away. The Pocket only says that it records, so `GestureController` remembers over a new link whose it is. After the app was quit nobody knows, and gestures listen to whatever runs.
- **Assistants** (`Connect/`): an HTTP server on `127.0.0.1` with one secret address per app, speaking MCP 2026-07-28 without sessions and the older revisions. `ClaudeExtension` writes the `.mcpb` that Claude installs, with a small relay in `mac/Resources/claude-extension.js` run by Claude's own Node, which first lets Open Pocket prove that it knows the address, because another program could have taken the port. **Disconnect** gives an app a new address. The port stays the same once an app is connected.
- **`@State` isn't available**, because the macro plugin ships only with Xcode. Views use `Box` with `@StateObject`.
- **Command-line options:** `--snapshot <dir>` renders every screen (from a built `.app`, or the title font is missing), `--recordings-folder <dir>` uses that folder as the library, `--loopback-test <mp3>` plays a file into Pocket Mic without a window. Start that one with `open`: from a terminal, macOS asks for the microphone in the terminal's name.

**Pocket Mic** is a 48 kHz stereo loopback device installed in `/Library/Audio/Plug-Ins/HAL`. `sudo killall coreaudiod` loads it without a restart.

## Checks

| Command | Covers |
| --- | --- |
| `npm run check` | Types, lint, Node tests, Expo versions |
| `npm run test:recorder-native`, `test:export-native`, `test:icloud-native`, `test:transcription-native`, `test:wifi-native`, `test:chatgpt-native` | The Swift modules |
| `bash mac/Tests/run.sh` | The whole Mac app without its entry point |

They need no recorder, account or internet connection. What they can't show is listed in [development.md](../development.md#what-to-verify-on-hardware).

Look at iPhone screens in an **iPhone 18 Pro** simulator, never in the foldable iPhone Duo (owner's rule). With Xcode 27.1 that means iOS 27.0, because Apple's iOS 27.1 simulator runs only the Duo: `xcodebuild -downloadPlatform iOS -buildVersion 24A434`. The simulator has no Bluetooth.

## Distribution

[iPhone](../testflight.md) and [Mac](../mac-release.md), one App Store Connect app. Both pages have the build tables and the texts. `expo.ios.buildNumber` is raised by hand; the Mac takes the time. App Store Connect can be driven through its API with a team key; none is in this repository, which is public.
