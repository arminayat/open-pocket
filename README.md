<p align="center">
  <img src="assets/images/icon.png" width="88" alt="">
</p>
<h1 align="center">Open Pocket</h1>
<p align="center">
  Save recordings from your Pocket to your iPhone. Use the same recorder to dictate on your Mac.
</p>
<p align="center">
  <a href="https://testflight.apple.com/join/qkq1GB2v"><img alt="Join the TestFlight beta for iPhone and Mac" src="https://img.shields.io/badge/TestFlight-Join_the_beta-0066CC"></a>
  <a href="#set-up-your-iphone"><img alt="iPhone" src="https://img.shields.io/badge/iPhone-18181B"></a>
  <a href="#set-up-your-mac"><img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-18181B"></a>
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/License-MIT-247A45"></a>
</p>

<p align="center">
  <img src="docs/images/iphone-recordings-illustration.png" width="23%" alt="Illustration of the iPhone library with recordings grouped by day">
  <img src="docs/images/mac-recordings.png" width="75%" alt="Mac Recordings showing the same library with audio, summary, transcript and notes">
  <br>
  <sub>One library through iCloud Drive. iPhone illustration and Mac screenshot with sample recordings.</sub>
</p>

**[Join Open Pocket Beta on TestFlight](https://testflight.apple.com/join/qkq1GB2v)** on iPhone or Mac. Use the same invitation on both devices. TestFlight shows which builds are available.

You need a Pocket recorder that you’ve already activated with the official Pocket app. Open Pocket is an independent, unofficial project. Keep your original recordings while you try the beta.

[Start on iPhone](#set-up-your-iphone) · [Connect a Mac](#set-up-your-mac) · [Transcription and AI](#transcription-and-ai) · [iCloud](#icloud-drive) · [Troubleshooting](#troubleshooting) · [Build from source](#build-from-source)

## What you can do

| On iPhone | On Mac |
| --- | --- |
| Download recordings automatically over Bluetooth. Play and share MP3s offline. | [Dictate](docs/images/mac-dictate.png) with the Pocket’s side button and a hotkey-based dictation app. |
| Write Markdown notes, transcribe audio and generate titles and summaries. | [Map taps and swipes](docs/images/mac-gestures.png) to keyboard shortcuts, apps, Shortcuts and media controls. |
| Sync saved recordings and text through iCloud Drive if you choose. | Browse the synced library, read notes and transcripts, and play audio in the TestFlight build. |

You can download, listen and take notes without an AI account. Open Pocket has no subscription or recording server. Optional providers and dictation apps may charge for use.

## Set up your iPhone

1. **Release the Bluetooth connection.** Check that your recorder works in the official Pocket app, then close that app and disconnect any other device using the recorder. Pocket connects to one device at a time.
2. **Sign in.** Install Open Pocket from TestFlight. In **Settings → Set up your recorder**, tap **Sign in to Pocket** with the account you used to activate the recorder. You can skip ChatGPT.
3. **Connect.** Wake the recorder with its button. Tap **Find nearby Pocket**, allow Bluetooth access, choose **Select** beside your recorder, then tap **Connect**. Look for its battery level and firmware version.
4. **Play your first recording.** Open **Recordings**. A green check means the MP3 is saved on your iPhone. Open it to play, share or add a note. If the list is empty, make a short recording, stop it and tap refresh.

**Settings → Download new recordings** is on by default. Bluetooth downloads run one at a time and can continue in the background while Pocket is nearby. An interrupted download starts over on reconnect. There’s no Wi-Fi selector in the app.

## Set up your Mac

For dictation, use macOS 14 or later and install a dictation app such as Hex, OpenWhispr, Wispr Flow or Superwhisper. Check that its keyboard shortcut works in a text editor. If you only want to read your library, skip to [iCloud Drive](#icloud-drive).

Install the Mac app from the [TestFlight invitation](https://testflight.apple.com/join/qkq1GB2v). Its five-step setup runs entirely on the Mac, with a drawing for each step. You don’t need the iPhone app.

1. **Sign in.** Click **Sign in to Pocket** and use the account that activated your recorder. Your browser opens; the Mac uses that account’s key, so the official Pocket app keeps working. Under **Other ways to add the key** you can instead:
   - **Pair my Pocket** after a hardware reset (triple-click the side button, then hold it until the red blinking stops). The Mac gives it a new key. The official Pocket app then can’t connect until you pair the recorder there again.
   - **Paste key** from Open Pocket on iPhone (**Settings → Open Pocket for Mac → Copy key**) or another Mac.

   The key is saved once the recorder accepts it. With iCloud Keychain on, the TestFlight apps share that key: your other Macs and your iPhone (same Apple Account) pick it up by themselves. Anyone with this key can connect to your recorder.
2. **Connect.** Pocket connects to one device at a time, so close the official app and, in the iPhone app, tap **⋯ → Disconnect** on the recorder card. Allow Bluetooth on the Mac and wake Pocket. The step turns green when it connects.
3. **Install Pocket Mic.** When you’re off any calls, choose **Copy agent prompt** and paste it into an agent that can run commands on your Mac. Or choose **Copy command & open Terminal**, press **⌘V**, then Return. Approve the macOS dialog yourself. Audio pauses briefly and the step turns green when the driver loads. [See the setup screen and instructions for older builds](mac/README.md#install-pocket-mic).
4. **Choose your dictation app.** With [Hex](mac/README.md#hex), choose Hex and click **Turn it on in Hex**: Open Pocket asks Hex to dictate from Pocket Mic directly, without a hotkey. For other apps, choose your dictation app, shortcut and hotkey style in Open Pocket. Set the dictation app’s microphone to **System default**. Open Pocket switches to Pocket Mic while you speak and switches back afterward. **Settings → Microphone** chooses which mic it returns to.
5. **Allow Accessibility.** Click **Open System Settings** and enable **Open Pocket** under **Privacy & Security → Accessibility** (on macOS 27: **Device Control and Data Access**, listed as **OpenPocket**) so it can press your dictation hotkey. With Hex this is optional: only gesture actions that press keys (slides, media, meeting mute) need it, so you can **Skip** it.

**Try it.** Put the side switch in **Normal** mode. Click in a blank note, press the Pocket’s side button, speak, then press again. Your dictation app should type into the note.

### Use gestures

Switch to **Call** mode and turn on **Gestures**. Tap the back twice for play/pause or three times for the next track. In **Set up actions**, add a preset for media, slides in Keynote and PowerPoint, or Zoom, Teams and Slack calls. You can also give each app its own actions. A quiet tick and a short label confirm each action. **Teach Open Pocket your taps** calibrates tap locations.

**While gestures are on, Pocket records audio and keeps that recording on the recorder.** Turn gestures off when you’re done. See the [Mac guide](mac/README.md) for calibration, shortcuts and differences between builds.

## Transcription and AI

On iPhone, open a downloaded recording to get started. These are separate, optional services.

| Task | Set up on iPhone | What leaves your device |
| --- | --- | --- |
| Turn audio into text | **Settings → Transcription**. Choose OpenAI, Deepgram, AssemblyAI, ElevenLabs or Groq, save your API key and choose a model. | **Transcribe** sends audio to that provider and uses its API billing. A ChatGPT subscription doesn’t cover transcription. |
| Generate a title and summary | **Settings → AI**. Connect ChatGPT, OpenAI, Claude or OpenRouter. Finish a transcript first. | **Summarize** sends transcript text to the selected service. ChatGPT uses your plan’s limits. Other options use API billing or credits. |

Try one recording first. Review the confirmation and keep Open Pocket open while it processes. You can copy the transcript, rewrite a summary or edit your own notes separately.

**Transcribe automatically** and **Summarize automatically** are separate opt-ins. Each can process an existing backlog while the app is open. Check the count before confirming, since each request can incur charges. Both skip recordings imported from iCloud. You can process those manually.

<details>
<summary>File limits, retries and billing</summary>

Open Pocket accepts up to 25 MB per recording for OpenAI and Groq, or 500 MB for Deepgram, AssemblyAI and ElevenLabs. AssemblyAI and ElevenLabs also have a 10-hour limit. The app doesn’t split or truncate files.

Saving a key may check access and retrieve models. It doesn’t upload audio. Resume an interrupted AssemblyAI job when offered. Retrying a request can incur a second charge. Cancelling locally or removing a key may leave work, charges or data with the provider. See the pricing and privacy links in Settings.

</details>

## iCloud Drive

1. Enable iCloud Drive on both devices with the same Apple Account.
2. On iPhone, turn on **Settings → iCloud sync** and confirm copying your saved library. Sync is off by default.
3. Open **Recordings** in the Mac TestFlight app. The library is read-only. Audio downloads when you press play. You can also browse **iCloud Drive → Open Pocket** in Files or Finder.

Each recording has a folder with the MP3, metadata and any saved transcripts, summaries and notes. Edit notes in Open Pocket on iPhone. Changes to exported text files aren’t imported. Earlier versions can remain in iCloud. Turning sync off keeps existing copies, and deleting a cloud file doesn’t delete the local recording.

## Troubleshooting

| Problem | What to try |
| --- | --- |
| Pocket doesn’t answer | Close the official app, disconnect the other device, wake the recorder and retry. On iPhone use **Settings → ⋯ → Reconnect**. |
| Pocket sign-in fails | On iPhone, under **Advanced connection**, try **Personal API key** from Pocket’s **Settings → Developer → API Keys**, or **Device key** if you already have the 16-character key. On Mac, if the recorder rejects your account’s key, it was paired with another key: paste that key, or reset the recorder and use **Pair my Pocket** under **Other ways to add the key**. To replace a key later, use the **Key** menu in **Settings → Recorder**. |
| **Open Pocket for Mac** is missing on iPhone | Connect and verify the recorder first. The row appears under the recorder card after Pocket accepts your key. |
| The Pocket Mic step stays gray after a restart | A Finder alias survives restarts. The [Pocket Mic installer](mac/README.md#repair-pocket-mic) can replace it and check the device. |
| The button starts recording but no text appears | Check **Normal** mode, Accessibility, the hotkey style and **System default** input. [Test dictation](mac/README.md#test-dictation). |
| Mac Recordings is empty | Use the TestFlight build, check both Apple Accounts and open the info button beside **iCloud sync** on iPhone to run **Sync now**. |

Still stuck? Use TestFlight feedback or email [hi@arminayat.com](mailto:hi@arminayat.com). Include your platform, build and the step that failed. On iPhone, **Settings → Debug** can export a diagnostic report. Review it before sharing and leave out keys, account details and private recordings.

### Frequently asked questions

**How do I switch back to iPhone?** Right-click the Mac’s menu-bar icon and choose **Release Pocket for iPhone**, or lock the Mac. On iPhone, choose **Settings → ⋯ → Reconnect** on the recorder card. You can keep the key on both devices. On the Mac, **Connect to Pocket** or unlocking takes the recorder back.

**Will I lose my downloads if I forget the recorder?** No. **Disconnect** releases Bluetooth. **Forget this recorder** also removes the saved connection, so you’ll need to set it up again. Both leave saved recordings on the iPhone.

**Can I use Android?** This repository includes apps for iPhone and Mac and a Python CLI for macOS. There’s no Android app.

## Build from source

Clone [arminayat/open-pocket](https://github.com/arminayat/open-pocket) and follow the guide for your platform.

- [iPhone development and checks](docs/development.md) — Expo, TypeScript, Swift modules and a signed development build.
- [Mac build and offline checks](mac/README.md#build-and-run) — SwiftUI, Swift Package Manager and the [Pocket Mic driver](driver).
- [Command-line tools](cli/README.md) — the Python `pocket` CLI for macOS.
- [iPhone TestFlight releases](docs/testflight.md) · [Mac distribution and signing](docs/mac-release.md)

## Privacy and license

Open Pocket stores device credentials in Keychain. Signing in to Pocket, on iPhone or Mac, doesn’t upload recordings. Your dictation app handles live audio under its own privacy terms. Read the [privacy notice](docs/privacy.md) before enabling cloud features. Only record, share or upload material you’re authorized to process.

[MIT license](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md). The recorder protocol work builds on Shah Baig’s [Pocket Libre](https://github.com/shahcolate/pocket-libre/tree/42fad3b838b9507f25c6544875e2f4c8b07db763). Pocket Mic uses [libASPL](driver/third_party/libASPL).

### Disclaimer

Open Pocket is an independent, non-commercial project. It has no affiliation with, endorsement from or support from Open Vision Engineering, Inc. Pocket and related names belong to their owners. Open Pocket uses no Pocket logos, app code, firmware or assets. It doesn’t activate recorders, modify firmware or delete recordings from the device.

The software is experimental and provided “as is” under the MIT license. Using it may conflict with Pocket’s terms and could affect your account or vendor support. You’re responsible for complying with applicable recording and consent laws.
