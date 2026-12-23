# Open Pocket for Mac

Use your Pocket as a microphone for dictation, tap it to run shortcuts, or listen to recordings synced from your iPhone. Click the menu-bar icon to open the window. Right-click for quick actions.

[Join the TestFlight beta](https://testflight.apple.com/join/qkq1GB2v) · [Set up](#set-up) · [Repair Pocket Mic](#repair-pocket-mic) · [Test dictation](#test-dictation) · [Build and run](#build-and-run)

| macOS 14 or later | TestFlight | Local or Developer ID build |
| --- | --- | --- |
| Pocket Mic | Agent prompt or one Terminal command | Click **Install Pocket Mic** and approve the administrator prompt |
| Recordings from iCloud | Read-only access | Unavailable |
| Gestures | Hotkeys, media keys, apps and Shortcuts | Also supports shell commands |

## Set up

The first launch opens a five-step setup: **Account**, **Connect**, **Pocket Mic**, **Dictation app** and **Accessibility** (optional with Hex: only gesture actions that press keys need it). Each step has a drawing of what it does and turns green when it's done. Everything happens on the Mac, so you don't need the iPhone app. Click a step in the bar at the top to jump to it. **Set up later** closes the setup. Reopen it from **Set up** in the sidebar or **Settings → Run setup again**. A Mac that an earlier build already set up skips it.

![The Account step with Sign in to Pocket and a drawing of the key](../docs/images/mac-setup.png)

1. **Account.** Click **Sign in to Pocket** and sign in in your browser with the account that activated the recorder. The Mac uses your account’s key, the one the official app pairs with, so the official app keeps working. **Other ways to add the key** offers two alternatives.
   - **Pair my Pocket** needs no account. Hardware-reset the recorder first: triple-click the side button so the light blinks red, then hold it until the red blinking stops and the light pulses blue. The Mac sends a new random key, which a reset Pocket keeps. The official app can’t connect until you pair the recorder there again.
   - **Paste key** takes the key from Open Pocket on iPhone, after **Settings → Open Pocket for Mac → Copy key** there. Universal Clipboard requires the same Apple Account and Handoff. You can also type the key and click **Save key**.

   A sign-in or pairing key is saved only once the recorder accepts it, so the step turns green when the recorder connects. The TestFlight build then shares the key through iCloud Keychain. Your other Macs and Open Pocket on iPhone (same Apple Account, iCloud Keychain on) get it without any of these steps.
2. **Connect.** Allow Bluetooth, keep the recorder close and press its button once if it’s asleep. Pocket connects to one device at a time. Disconnect it in Open Pocket on iPhone (**⋯ → Disconnect**) and quit the official Pocket app first. The step turns green when the battery level appears.
3. **Pocket Mic.** Install the virtual microphone as described [below](#install-pocket-mic).
4. **Dictation app.** Choose your app and its hotkey, as in [Test dictation](#test-dictation), or set up [Hex](#hex).
5. **Accessibility.** Click **Open System Settings** and turn on Open Pocket under **Privacy & Security → Accessibility** (on macOS 27: **Device Control and Data Access**, listed as **OpenPocket**). This lets it press your dictation app’s hotkey. [Hex](#hex) doesn’t need it, so with Hex the step is optional: allow it only for gesture actions that press keys, or click **Skip**.

Open Pocket contacts Pocket’s servers only while you sign in. It asks once for your account ID, keeps the derived key and discards the sign-in. Keep the key private, because anyone with it can connect to your recorder. Open Pocket clears the clipboard after a successful paste. To replace the key, use the **Key** menu in **Settings → Recorder**. If the connection stalls, use **Reconnect** in the same section.

TestFlight builds 202612180951 to 202612181030 offer the same choices on a single **Set up** page. Earlier builds start with **My iPhone is connected** instead of sign-in. In Open Pocket on iPhone, tap **Settings → Open Pocket for Mac → Copy key**, then click **Paste key** on the Mac.

Already have a device key from the [CLI](../cli/README.md#the-session-key)? Type it under **Other ways to add the key** and click **Save key**. The Mac accepts 8–64 printable ASCII characters excluding spaces and `&`. TestFlight keeps its own Keychain item.

## Install Pocket Mic

Pocket Mic is the virtual microphone that carries the recorder’s audio to your dictation app. You need administrator access. Wait until you’re off any calls, since reloading Core Audio interrupts sound briefly.

For a **local or Developer ID build**, click **Install Pocket Mic** in the setup’s Pocket Mic step and approve the prompt.

In **TestFlight**, pick either method in the Pocket Mic step. If you see **Show Pocket Mic in Finder** instead, follow the [older build instructions](#older-builds).

- **Copy agent prompt** — Paste the prompt into an agent with permission to run local commands. It asks the agent to run the bundled installer, check the device and explain any error. Never paste your administrator password or recorder key into chat.
- **Copy command & open Terminal** — Press **⌘V**, then Return in Terminal. **View command** shows exactly what will run.

Approve the macOS administrator dialog yourself. The installer checks for a working device first. If installation is needed, it verifies the signature of the bundled driver, backs up an existing Pocket Mic driver or Finder alias, installs the copy and reloads Core Audio. No Finder drag or reboot is needed.

![The Pocket Mic step with the agent prompt and Terminal options](../docs/images/mac-pocket-mic.png)

## Repair Pocket Mic

If the Pocket Mic step stays gray, use **Settings → General → Pocket Mic → Setup help**. The installer can repair a Finder alias left by a previous build. It stops if it finds an unexpected file or symbolic link. Leave that item in place and include the error in your feedback.

For a read-only check, expand **View command** and append ` --check` to the command in Terminal. A working installation reports that Pocket Mic is ready for input and output. Confirm that **System Settings → Sound → Input** lists **Pocket Mic**. Keep your usual input selected. [Test dictation](#test-dictation) separately.

### Older builds

If your build only offers **Show Pocket Mic in Finder**, first check TestFlight for an update. If you still need the old setup, the following prompt works with a local agent even when the app lacks the installer.

```text
Help me install Pocket Mic for the TestFlight version of Open Pocket on this Mac.
Check whether Pocket Mic already has working input and output channels. If so, leave it alone.
Otherwise verify the signed Pocket Mic.driver inside Open Pocket.app/Contents/Resources.
Back up any Finder alias at /Library/Audio/Plug-Ins/HAL/Pocket Mic.driver and copy the real
driver bundle there with root:wheel ownership. Stop if anything unexpected is in the way.
Warn me before restarting Core Audio. Let me authorize changes directly on my Mac.
Never ask for passwords or the recorder key in chat. Leave other drivers and settings alone.
Verify Pocket Mic in system_profiler SPAudioDataType and report what you could confirm.
```

For manual setup, click **Show Pocket Mic in Finder**, select the bundled driver and press **⌘C**. In the HAL folder, check any existing **Pocket Mic.driver** with **⌘I**. If its kind is **Alias**, move only the alias to your Desktop. Paste the actual driver with **⌘V** into the empty destination and approve the copy. Then run `sudo killall coreaudiod` in Terminal. This command alone cannot fix an alias.

To check both the installed bundle and the device from Terminal, run these read-only commands.

```sh
ls -ld "/Library/Audio/Plug-Ins/HAL/Pocket Mic.driver"
file "/Library/Audio/Plug-Ins/HAL/Pocket Mic.driver/Contents/MacOS/PocketMic"
system_profiler SPAudioDataType | grep -A 6 'Pocket Mic:'
```

The first line should start with `d` for directory. The second command should identify a Mach-O binary. The last should show **Pocket Mic** with two input channels at 48 kHz. If the binary exists but the device is missing after reloading, include these results and your macOS and Open Pocket versions in [feedback](../README.md#troubleshooting).

## Test dictation

1. Open a blank note and confirm your dictation app can type using its own keyboard shortcut.
2. In Open Pocket, click **Open System Settings** and allow **Open Pocket** under **Privacy & Security → Accessibility** (on macOS 27: **Device Control and Data Access**, listed as **OpenPocket**). This lets it press hotkeys and media keys.
3. In **Settings → Dictation**, choose the app and click **Its hotkey**. For Option alone, press and release **Left Option** or **Right Option** to match your dictation app. For a combination, hold Option while pressing the other key. Press Esc to cancel. Match **Press to start and stop** or **Hold while talking** to the way the *keyboard* shortcut works. The Pocket button always uses two presses.
4. In your dictation app, set the microphone to **System default**. When you press the button, Open Pocket switches the Mac’s input to Pocket Mic, then switches back when you finish. Use **Settings → Microphone** to change this.
   - **Then switch back to** chooses the mic to return to. The default is the mic you used before. If the chosen mic isn’t connected, it falls back to the mic you used before, then the built-in mic.
   - **Mac input now** shows the current input. Click **Switch back** if it’s still on Pocket Mic.
   - To select Pocket Mic in your dictation app yourself, turn off **Switch to Pocket Mic while dictating**.
5. Put the recorder’s switch in **Normal** mode. Click in the note, press the side button once, speak, then press again. Your dictation app should insert the text at the cursor.

![Dictate showing the connected recorder, configured hotkey and Pocket Mic status](../docs/images/mac-dictate.png)

Open Pocket also switches back when it quits. After a crash, it switches back the next time it opens. If pressing the button only starts a recording, turn off **Pause dictation**. If the keyboard shortcut works manually but Open Pocket can’t trigger it, verify the shortcut and Accessibility entry for the build you launched. After rebuilding locally, you may need to remove the old entry and add the new app again. **Recent dictations** can show text from OpenWhispr’s or Hex’s local history, read-only.

### Hex

[Hex](https://anoma.ly/hex/) works without a hotkey. Choose **Hex** as the dictation app: Open Pocket asks the running Hex, through Hex’s local API on this Mac, to dictate from **Pocket Mic** for each press and to stop on the next. Hex pastes the text as usual. Your Hex microphone, shortcut and the Mac’s default input stay as they are, so **Settings → Microphone** has nothing to switch, and Open Pocket needs no Accessibility permission for it. The first time, click **Turn it on in Hex** in the setup’s Dictation app step: it turns on Hex’s **Labs › Pick the microphone from the CLI**, which lets Open Pocket name the microphone. Hex must be running.

In **Recordings**, a recording the iPhone hasn’t transcribed offers **Transcribe with Hex**. Hex transcribes it offline with the speech model you dictate with. The transcript stays on this Mac; it isn’t added to the iPhone’s library.

## Gestures

Switch to **Call** mode to use the contact microphone. Turn on **Gestures**, then tap twice for play/pause or three times for the next track. **Pocket keeps a recording while gestures are on.** Turn them off when you finish.

![Gestures showing a tap location, confidence and the resulting action](../docs/images/mac-gestures.png)

- **Set up actions** maps one, two or three taps or a swipe to an action. You can require a tap location and a minimum confidence. **In which app** limits an action to one app. While that app is in front, its actions replace the ones set for any app for that gesture.
- **Presets** at the top of **Set up actions** add several actions at once. **Add** replaces your actions for the same gestures in the same apps. **Remove** deletes only the preset’s actions.
  - **Media remote**, in any app: 2 taps play or pause, 3 taps skip ahead and a swipe goes back.
  - **Presentation remote**, in Keynote and PowerPoint: 2 taps for the next slide and 3 taps for the previous one.
  - **Meeting controls**: 2 taps mute or unmute in Zoom (⇧⌘A), Microsoft Teams (⇧⌘M) and Slack huddles (⇧⌘Space). 3 taps turn the camera on or off in Zoom (⇧⌘V) and Teams (⇧⌘O). If you changed these shortcuts in the meeting app, edit the actions to match.
- When an action runs, Open Pocket plays a quiet tick and shows what ran at the top of the screen. A failed action plays a low tone and shows why. Turn either off in **Settings → Gestures**.
- **Teach Open Pocket your taps** takes about two minutes. Follow the prompts for taps, swipes, grip and rubbing, then tap each side six times. The app trains a location model and suggests a threshold. You can choose to keep the session audio and prompt timings locally.

## Share the Pocket with your iPhone

Pocket connects to one device at a time. To use it with Open Pocket on iPhone, right-click the menu-bar icon and choose **Release Pocket for iPhone**. Then reconnect on the iPhone with **Settings → ⋯ → Reconnect**. **Settings → Recorder** and the recorder card’s **⋯** menu have the same button. The Mac leaves the recorder alone until you choose **Connect to Pocket**.

**Release when this Mac locks** in **Settings → Recorder** is on by default. Open Pocket then lets go when the screen locks or the Mac sleeps, and reconnects when you unlock. It doesn’t reconnect if you released the recorder yourself.

## Battery and the menu-bar icon

The sidebar shows the recorder’s battery, in orange when it’s at 20% or lower. With **Settings → Recorder → Low battery warning** on, Open Pocket sends a notification at 20% and again at 10%. Allow notifications when macOS asks. Warnings start again after the recorder charges past 30%.

Click the menu-bar icon to open the window. Right-click it for these items.

- The recorder’s status, and its battery level when low.
- **Copy last dictation**, when your dictation app is OpenWhispr or Hex.
- **Recent recordings** lists the five newest after you open **Recordings** in the TestFlight build. Before that, the menu shows **Open Recordings…**.
- **Gestures** and **Pause dictation**.
- **Release Pocket for iPhone** or **Connect to Pocket**.
- **Show Open Pocket**, **Settings…** and **Quit Open Pocket**.

## Recordings

[Enable iCloud sync on iPhone](../README.md#icloud-drive), then open **Recordings** in the Mac TestFlight build. You can do this without connecting the recorder or installing Pocket Mic. The Mac reads the library only after you open this pane. It downloads text automatically and fetches audio when you press play. Edit notes on iPhone.

The reader follows the [iPhone archive format](../src/lib/icloud/archive.ts). It groups matching audio checksums, chooses the newest valid document of each kind, and checks audio size and SHA-256 before playback. It never writes to the iCloud folder.

## Build and run

Install the Xcode Command Line Tools (Swift 6). Run these commands from the repository root. The Swift package builds a local app without an Xcode project.

```sh
mac/build-app.sh                 # → "mac/build/Open Pocket.app", ad-hoc signed, Pocket Mic inside
open "mac/build/Open Pocket.app"
```

`SIGN_IDENTITY`, `UNIVERSAL=1` and `BUILD_NUMBER` change how it signs and
builds, and `APP_STORE=1` makes the sandboxed TestFlight variant (its iCloud
entitlements need Apple's provisioning profile, so it only runs once installed
from TestFlight). `mac/release.sh` makes a Developer ID–signed, notarized zip
and `mac/testflight.sh` uploads to TestFlight
([../docs/mac-release.md](../docs/mac-release.md)). The app icon is
`Resources/AppIcon.icns`, made from the iPhone icon by
`xcrun swift mac/make-icon.swift assets/images/icon.png mac/Resources/AppIcon.icns`.

## Checks without a Pocket

Run these checks from the repository root with the Command Line Tools. The hotkey checks construct keyboard events in memory without sending them to other apps. The gesture checks cover per-app actions, presets and battery warnings in a throwaway defaults domain.

```sh
mkdir -p mac/build
xcrun swiftc mac/Sources/OpenPocket/Dictation/Hotkey.swift mac/Tests/HotkeyChecks.swift -o mac/build/hotkey-checks
mac/build/hotkey-checks
xcrun swiftc -parse-as-library mac/Sources/OpenPocket/Pocket/PocketAccount.swift mac/Sources/OpenPocket/Pocket/LoopbackCallback.swift mac/Sources/OpenPocket/Pocket/Keystore.swift mac/Tests/AccountChecks.swift -o mac/build/account-checks
mac/build/account-checks
xcrun swiftc mac/Sources/OpenPocket/Support.swift mac/Sources/OpenPocket/Settings.swift \
  mac/Sources/OpenPocket/Dictation/Hotkey.swift mac/Sources/OpenPocket/Gestures/GestureRules.swift \
  mac/Sources/OpenPocket/Gestures/GestureDetector.swift mac/Sources/OpenPocket/Gestures/GesturePresets.swift \
  mac/Sources/OpenPocket/Pocket/{BatteryWarnings,RecorderState}.swift mac/Tests/GestureChecks.swift -o mac/build/gesture-checks
mac/build/gesture-checks
xcrun swiftc -parse-as-library mac/Sources/OpenPocket/Support.swift mac/Sources/OpenPocket/Pocket/RecorderClock.swift \
  mac/Sources/OpenPocket/Recordings/{RecordingArchive,RecordingLibrary,ArchiveFolder}.swift \
  mac/Tests/RecordingsChecks.swift -o mac/build/recordings-checks
mac/build/recordings-checks
```

The recordings checks cover local days and times and folder titles with made-up documents. The account checks cover key derivation, pairing keys and Pocket's account replies with sample data, plus a real redirect to a local listener. They never contact Pocket.

Run `bash mac/Tests/PocketMicChecks.sh` with the signed TestFlight app in Applications to test a clean install, replacement, Finder alias repair and refusal cases in a temporary directory. The test substitutes the system destination and skips authorization, ownership changes and the audio restart.

For the app checks below, build the local app first and supply your own sample files where needed.

```sh
"mac/build/Open Pocket.app/Contents/MacOS/OpenPocket" --loopback-test file.mp3       # audio path into Pocket Mic
"mac/build/Open Pocket.app/Contents/MacOS/OpenPocket" --gesture-test "session-folder"   # detector on a recorded session
"mac/build/Open Pocket.app/Contents/MacOS/OpenPocket" --train-locations "session-folder" out.json
"mac/build/Open Pocket.app/Contents/MacOS/OpenPocket" --snapshot "mac/build/previews"               # render every screen and setup step to PNG with sample data
"mac/build/Open Pocket.app/Contents/MacOS/OpenPocket" --recordings-test "recording-folder"     # parse a folder laid out like the container's Documents/; counts only
"mac/build/Open Pocket.app/Contents/MacOS/OpenPocket" --recordings-folder "recording-folder"   # run with Recordings reading that folder instead of iCloud
```

The gesture detector is a port of the original Python prototype. On the two
recorded test sessions it gets 25/30 (gesture set) and 46/49 (location set),
against 24/30 and 47/49 for the Python. The built-in location model
(`Resources/location-samples-default.json`, 48 taps) scores 39/48 when each
tap is held out of training. Gesture confidence is a heuristic from tap
loudness, sharpness and rhythm, and is new in this port.

## Notes

- Bluetooth uses only the documented command (`001120a2…` for writes, with
  response like the vendor app, else `001120a3…`; replies on `001120a3…`) and audio
  (`001120a1…`) characteristics. A login that gets no reply within 6 s is dropped
  and reconnected (a new link sometimes goes silent, per Pocket Libre's
  PROTOCOL.md); after two silent logins the status says the Pocket isn't answering. Never subscribe to the vendor's other
  services: that turned the LED magenta and dropped the link.
- **Sign in to Pocket** follows the iPhone app’s flow. It uses OAuth with PKCE and per-sign-in client
  registration, with a one-time listener on `127.0.0.1` for the browser’s return. It then makes one
  `get_account_info` call to Pocket’s account tool and derives the key from the account ID. The
  sandboxed TestFlight build needs the network client and server entitlements for this.
- `--snapshot` saves sample gesture actions and a hotkey through the normal stores, then restores the
  build’s saved settings when it finishes.
- The Command Line Tools SDK lacks the SwiftUI macro plugin, so `@State` isn't
  available. Views hold a `Box` in `@StateObject` instead.
- Instrument Serif is bundled under the SIL Open Font License
  (`Resources/Fonts/OFL.txt`).
