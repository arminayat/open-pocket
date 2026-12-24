# Open Pocket for Mac

Use your Pocket as a microphone for dictation, tap it to run shortcuts, and keep, read and search everything it records. Click the menu-bar icon to open the window. Right-click for quick actions.

[Join the TestFlight beta](https://testflight.apple.com/join/qkq1GB2v) · [Set up](#set-up) · [Dictation](#test-dictation) · [More with the button](#more-with-the-button) · [Gestures](#gestures) · [Recordings](#recordings) · [Repair Pocket Mic](#repair-pocket-mic) · [Build and run](#build-and-run)

| macOS 14 or later | TestFlight | Local or Developer ID build |
| --- | --- | --- |
| Pocket Mic | One Terminal command, or a prompt for an AI agent | Click **Install Pocket Mic** and approve the administrator prompt |
| Recordings | In iCloud Drive, shared with your iPhone and other Macs | On this Mac only |
| Gestures | Hotkeys, media keys, apps and Shortcuts | Also supports shell commands |

## Set up

The first launch opens the setup. Recordings need two steps, **Account** and **Connect**. Then choose **I only want my recordings**, or **Set up dictation** for three more: **Pocket Mic**, **Dictation app** and **Accessibility**. Each step has a drawing of what it does and turns green when it’s done. Everything happens on the Mac, so you don’t need the iPhone app.

Click a step in the bar at the top to jump to it. **Set up later** closes the setup. Reopen it from **Set up** in the sidebar, or with **Run setup again** at the end of **Settings**. The **Dictate** page offers dictation later, too. A Mac that an earlier build already set up skips the setup.

![The Account step with Sign in to Pocket and a drawing of the key](../docs/images/mac-setup.png)

1. **Account.** Click **Sign in to Pocket** and sign in in your browser with the account that activated the recorder. The Mac uses your account’s key, the one the official app pairs with, so the official app keeps working. **Other ways to add the key** offers two alternatives.
   - **Pair my Pocket** needs no account. Hardware-reset the recorder first: triple-click the side button so the light blinks red, then hold it until the red blinking stops and the light pulses blue. The Mac sends a new random key, which a reset Pocket keeps. The official app can’t connect until you pair the recorder there again.
   - **Paste key** takes the key from Open Pocket on iPhone, after **Settings → Open Pocket for Mac → Copy key** there. Universal Clipboard requires the same Apple Account and Handoff. You can also type the key and click **Save key**.

   A key from signing in or pairing is saved only once the recorder accepts it, so the step turns green when the recorder connects. A pasted or typed key replaces a working one only once the recorder accepts it, too. The TestFlight build then shares the key through iCloud Keychain. Your other Macs and Open Pocket on iPhone (same Apple Account, iCloud Keychain on) get it without any of these steps.
2. **Connect.** Allow Bluetooth, keep the recorder close and press its side button once if it’s asleep. It talks to one device at a time: close the official Pocket app. If your iPhone has Open Pocket, turn on **Share Pocket with my Mac** in its settings, then close it. The step turns green once your Pocket is connected.
3. **Pocket Mic.** Install the virtual microphone as described [below](#install-pocket-mic).
4. **Dictation app.** Choose the app you have and its hotkey, as in [Test dictation](#test-dictation). If you have none, get [Hex](#hex).
5. **Accessibility.** Click **Open System Settings** and turn on Open Pocket under **Privacy & Security → Accessibility** (on macOS 27: **Device Control and Data Access**, listed as **OpenPocket**). This lets it press your dictation app’s hotkey. [Hex](#hex) doesn’t need it, so with Hex the step is optional: allow it only for gesture actions that press keys and for [sending with one more press](#more-with-the-button), or click **Skip**.

Open Pocket contacts Pocket’s servers only while you sign in. It asks once for your account ID, keeps the derived key and discards the sign-in. Keep the key private, because anyone with it can connect to your recorder. After **Paste key**, Open Pocket clears the clipboard. To replace the key, use the **Key** menu in **Settings → Recorder**. If the connection stalls, use **Reconnect** in the same section.

In the public beta (build 202612232013) the same five steps follow one after another.

Already have a device key from the [CLI](../cli/README.md#the-session-key)? Type it under **Other ways to add the key** and click **Save key**. The Mac accepts 8–64 printable ASCII characters excluding spaces and `&`. TestFlight keeps its own Keychain item.

## Install Pocket Mic

Pocket Mic is the virtual microphone that carries the recorder’s audio to your dictation app. You need administrator access. Wait until you’re off any calls, since reloading Core Audio interrupts sound briefly.

For a **local or Developer ID build**, click **Install Pocket Mic** in the setup’s Pocket Mic step and approve the prompt.

In **TestFlight**, click **Copy command & open Terminal**, press **⌘V**, then Return, and enter your Mac password when macOS asks. **See the command** shows exactly what will run. If you see **Show Pocket Mic in Finder** instead, follow the [older build instructions](#older-builds).

Or let an AI agent do it: open **Or let an AI agent do it**, click **Copy the prompt** and paste it into an agent that can run commands on this Mac. The prompt asks it to run the bundled installer, check the device and explain any error. Enter your password only in the macOS dialog, and never paste your recorder key into a chat.

The installer checks for a working device first. If installation is needed, it verifies the signature of the bundled driver, backs up an existing Pocket Mic driver or Finder alias, installs the copy and reloads Core Audio. No Finder drag or reboot is needed.

![The Pocket Mic step with three instructions and the button that opens Terminal](../docs/images/mac-pocket-mic.png)

## Repair Pocket Mic

If the Pocket Mic step stays gray, open it again with **Set up** in the sidebar and run the installer once more. It can repair a Finder alias left by a previous build. It stops if it finds an unexpected file or symbolic link. Leave that item in place and include the error in your feedback.

For a read-only check, open **See the command**, run it with ` --check` at the end. A working installation reports that Pocket Mic is ready for input and output. Confirm that **System Settings → Sound → Input** lists **Pocket Mic**. Keep your usual input selected. [Test dictation](#test-dictation) separately.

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

![Dictate with the connected recorder, Hex as the dictation app and what each way to press the button does](../docs/images/mac-dictate.png)

Open Pocket also switches back when it quits. After a crash, it switches back the next time it opens.

If something dictation needs is missing, such as the hotkey, the Pocket’s button makes a recording instead. A notification says so, and the **Dictate** page says what to do. **Pause dictation** does the same on purpose. If the keyboard shortcut works manually but Open Pocket can’t trigger it, verify the shortcut and Accessibility entry for the build you launched. After rebuilding locally, you may need to remove the old entry and add the new app again. **Recent dictations** can show text from OpenWhispr’s or Hex’s local history, read-only.

### When nothing was typed

Start talking right after the press, even if your dictation app takes a moment: it gets everything from the first word. If it didn’t get the sound after all, a notification tells you why, and what you said isn’t lost. With [Hex](#hex) on this Mac, click **Copy the text** in the notification, on the **Dictate** page or in the menu-bar menu (**Copy what wasn’t typed**). Hex writes it down, and you paste it with **⌘V**. Open Pocket keeps the last one until you quit it. The recording is on your Pocket, too.

### More with the button

Turn these on under **Dictate → Your Pocket’s button**.

- **Send it, too.** Press once more right after the end, and Open Pocket hits Return as soon as the text is there, for a chat message or a prompt. It does so only in the app the text went to. Within two seconds of the end a press always means this, so wait that long before you dictate again. It needs the Accessibility permission, also with Hex.
- **Save a thought** (with Hex). Press twice quickly, talk after the tick, then press. Nothing is typed. The recording appears under **Recordings** with its text, and a notification shows how it begins. **Add thoughts to Reminders** makes a reminder of each one, too.

Don’t press three times in a row and hold the button: that is how a Pocket is reset.

**Types into**, on the same page and in the menu-bar menu, chooses one app that always gets the text, for example while you walk around the room. Open Pocket brings it to the front, and your dictation app types where its cursor was.

### Hex

[Hex](https://anoma.ly/hex/) works without a hotkey. Choose **Hex** as the dictation app: Open Pocket asks Hex, through its local API on this Mac, to dictate from **Pocket Mic** for each press and to stop on the next. Hex pastes the text as usual. Your Hex microphone, shortcut and the Mac’s default input stay as they are, so **Settings → Microphone** has nothing to switch, and Open Pocket needs no Accessibility permission for it. The first time, click **Turn it on in Hex** in the setup’s Dictation app step: it turns on Hex’s **Labs › Pick the microphone from the CLI**, which lets Open Pocket name the microphone. If Hex is closed, your next press opens it. If you use Hex with a hotkey so far, **Connect Hex directly** on the **Dictate** page does both steps.

Names, clean-up, spoken commands and pasting again are up to your dictation app. Open Pocket only gives it the sound.

Hex can also [transcribe your recordings](#transcripts). Dictation always goes first.

## Gestures

Switch to **Call** mode to use the contact microphone. Turn on **Gestures**, then tap twice for play/pause or three times for the next track. **Pocket keeps a recording while gestures are on.** Turn them off when you finish. If you are recording already, gestures wait until that recording ends. One exception: if you quit Open Pocket and open it again during a recording, it can’t tell who started that. Gestures then listen to it, and turning them off ends it.

![Gestures showing a tap location, confidence and the resulting action](../docs/images/mac-gestures.png)

- **Set up actions** maps one, two or three taps or a swipe to an action. You can require a tap location and a minimum confidence. **In which app** limits an action to one app. While that app is in front, its actions replace the ones set for any app for that gesture.
- **Presets** at the top of **Set up actions** add several actions at once. **Add** replaces your actions for the same gestures in the same apps. **Remove** deletes only the preset’s actions.
  - **Media remote**, in any app: 2 taps play or pause, 3 taps skip ahead and a swipe goes back.
  - **Presentation remote**, in Keynote and PowerPoint: 2 taps for the next slide and 3 taps for the previous one.
  - **Meeting controls**: 2 taps mute or unmute in Zoom (⇧⌘A), Microsoft Teams (⇧⌘M) and Slack huddles (⇧⌘Space). 3 taps turn the camera on or off in Zoom (⇧⌘V) and Teams (⇧⌘O). If you changed these shortcuts in the meeting app, edit the actions to match.
- When an action runs, Open Pocket plays a quiet tick and shows what ran at the top of the screen. A failed action plays a low tone and shows why. Turn either off in **Settings → Gestures**.
- **Teach your taps** takes about two minutes. Follow the prompts for taps, swipes, grip and rubbing, then tap each side six times. Open Pocket learns where you tap and suggests how sure it has to be. **Keep the sound of this practice** is off. Turn it on if you want to send us the sound because taps aren’t recognized.

## Share the Pocket with your iPhone

Pocket connects to one device at a time. If both your iPhone and this Mac should get recordings, turn on **Settings → Share Pocket with my Mac** in Open Pocket on the iPhone. The iPhone then looks for new recordings about every 15 minutes and lets go again. If the Mac doesn’t get the Pocket, close Pocket’s own app on the iPhone, then open Open Pocket there and leave it again.

To use the Pocket with Open Pocket on iPhone, right-click the menu-bar icon and choose **Release Pocket for iPhone**. Then reconnect on the iPhone with **Settings → ⋯ → Reconnect**. **Settings → Recorder** and the recorder card’s **⋯** menu have the same button. The Mac leaves the recorder alone until you choose **Connect to Pocket**.

**Release when this Mac locks** in **Settings → Recorder** is on by default. Open Pocket then lets go when the screen locks or the Mac sleeps, and reconnects when you unlock. It doesn’t reconnect if you released the recorder yourself.

## Battery and the menu-bar icon

The sidebar shows the recorder’s battery, in orange when it’s at 20% or lower. With **Settings → Recorder → Low battery warning** on, Open Pocket sends a notification at 20% and again at 10%. Allow notifications when macOS asks. Warnings start again after the recorder charges past 30%.

Click the menu-bar icon to open the window. Right-click it for these items.

- The recorder’s status, and its battery level when low.
- **Start recording** or **Stop recording** on the Pocket, and **Get n recordings** when some are waiting on it.
- **Copy what wasn’t typed**, when a dictation didn’t reach your dictation app and Hex is installed.
- **Copy last dictation**, when your dictation app is OpenWhispr or Hex.
- **Recent recordings** lists the five newest.
- **Gestures**, and **Pause dictation** and **Types into** if you dictate.
- **Release Pocket for iPhone** or **Connect to Pocket**.
- **Show Open Pocket**, **Settings…** and **Quit Open Pocket**.

## Recordings

New recordings arrive by themselves while the Pocket is near and you aren’t dictating. You don’t need the iPhone app or Pocket Mic for them.

![Recordings with a summary, to-dos, notes and a transcript with speakers](../docs/images/mac-recordings.png)

**Where they are.** The TestFlight build keeps the library in **iCloud Drive → Open Pocket**, so your iPhone (with [iCloud sync](../README.md#icloud-drive) on) and your other Macs have the same recordings, transcripts and notes. A local or Developer ID build keeps its own library on this Mac. **Settings → Recordings → Library → Show in Finder** opens either one.

**The first time.** If this Mac has no recordings yet, the card at the top of **Recordings** says how many are on your Pocket. **Get them** brings them over, and from then on new ones arrive by themselves. **Not now** leaves them there. Change it later with **Settings → Recordings → Get new recordings**. Bluetooth moves about 7 to 17 minutes of audio per minute, and pressing the Pocket’s button always goes first. If you press it to dictate while a recording is being sent, your first words can be missing from the typed text. A notification tells you, and the recording has all of them.

**Record.** Click **Record** on the card, or right-click the menu-bar icon and choose **Start recording**. After two hours a notification asks **Still recording?** with a button to stop. Change the time in **Settings → Recordings**.

**Read and listen.** Click a line of the transcript to hear it. Search looks through titles, speakers, summaries, notes and transcripts, and opens the right line. Recordings that are very short, have no words or were made while dictating wait under **Short and empty** at the end of the list, where you can delete them together.

**Correct.** Double-click a line to edit it. If you changed one word, Open Pocket offers to fix it everywhere. **Fix a word everywhere…** does the same directly, and new transcripts get the correction too. Click **Speaker 1** to give a voice its name. Undo with **⌘Z**.

**Delete.** **… → Delete…** removes a recording from this Mac, iCloud, your other devices and the Pocket. With **Delete audio, keep text** you keep the transcript, summary and notes. A device that is offline follows the next time it’s used.

### Transcripts

Open Pocket has no speech recognition of its own. It works with the app you already use.

- **Hex.** Turn on **Transcribe with Hex** at the top of **Recordings**, and every recording gets a transcript with times, free and offline. The text also reaches your iPhone. [Hex](https://anoma.ly/hex/) has to be running. For a single recording, use **Transcribe with Hex** on its page. **Transcribe again with Hex…** in its **⋯** menu asks before it replaces a transcript.
- **Any other app.** Click **Use another app…**, open the audio there, then paste the text or drop the file. Subtitle files keep their times and speaker names.
- **A cloud provider.** Set one up in Open Pocket on your iPhone. Deepgram, AssemblyAI and ElevenLabs also tell speakers apart.

Summaries and to-dos are written on the iPhone and appear here.

### Obsidian, folders and Reminders

- **Settings → Export → Choose a folder…** writes every recording as a Markdown note with its summary, to-dos, notes and transcript. In an Obsidian vault the notes go into an **Open Pocket** folder. **Include the audio** adds the MP3s. Open Pocket never overwrites a note you edited, and doesn’t bring back one you deleted.
- Click a to-do in a summary to add it to **Apple Reminders**, or **Add all to Reminders**. The reminder links back to the recording.

### Ask Claude or ChatGPT

Turn on **Settings → Claude and ChatGPT → Let them read your recordings**. Then ask, for example, “What did we agree on yesterday?”

- **Claude.** Click **Add to Claude**, then **Install** in Claude.
- **ChatGPT.** Click **Connect…** and follow the four steps in ChatGPT’s settings. The window tells you when it worked.
- **Claude Code, Codex and other apps.** **Copy…** has the command, or the address for any app that connects to MCP servers.

They can read titles, summaries, notes and transcripts while Open Pocket is open. They can’t hear the audio or change anything. What they read goes to Anthropic or OpenAI, like everything you type there. The address works only on this Mac and contains a secret, so don’t share it. An app’s **⋯** menu disconnects it. Turning the switch off ends all access at once.

### For developers

[docs/library-format.md](../docs/library-format.md) describes the files and the rules both apps follow. The Mac checks the size and SHA-256 of a recording before it plays or transcribes it.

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

```sh
bash mac/Tests/run.sh
```

This builds the app’s code together with its checks and runs them in under a minute, with the Command Line Tools only. They use a simulated Pocket, made-up recordings in temporary folders and a throwaway settings domain. Nothing reaches a Pocket, Hex, Pocket’s servers or your own library. The only network traffic is a redirect and a few requests on `127.0.0.1`.

Run `bash mac/Tests/PocketMicChecks.sh` with the signed TestFlight app in Applications to test a clean install, replacement, Finder alias repair and refusal cases in a temporary directory. The test substitutes the system destination and skips authorization, ownership changes and the audio restart.

For the app checks below, build the local app first and supply your own sample files where needed.

```sh
# audio path into Pocket Mic, without a window. Through `open`, or macOS asks for the microphone in your terminal’s name
open -n -g -j -W --stdout result.txt "mac/build/Open Pocket.app" --args --loopback-test "$PWD/file.mp3"
"mac/build/Open Pocket.app/Contents/MacOS/OpenPocket" --gesture-test "session-folder"   # detector on a recorded session
"mac/build/Open Pocket.app/Contents/MacOS/OpenPocket" --train-locations "session-folder" out.json
"mac/build/Open Pocket.app/Contents/MacOS/OpenPocket" --snapshot "mac/build/previews"               # render every screen and setup step to PNG with sample data
"mac/build/Open Pocket.app/Contents/MacOS/OpenPocket" --recordings-test "recording-folder"     # parse a folder laid out like the container's Documents/; counts only
"mac/build/Open Pocket.app/Contents/MacOS/OpenPocket" --recordings-folder "recording-folder"   # run with that folder as the library; the app also writes there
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
