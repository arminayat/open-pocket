<p align="center">
  <img src="assets/images/icon.png" width="88" alt="">
</p>
<h1 align="center">Open Pocket</h1>
<p align="center">
  Your Pocket’s recordings on your iPhone and Mac: transcribed, searchable and yours. The same recorder dictates on your Mac.
</p>
<p align="center">
  <a href="https://testflight.apple.com/join/qkq1GB2v"><img alt="Join the TestFlight beta for iPhone and Mac" src="https://img.shields.io/badge/TestFlight-Join_the_beta-0066CC"></a>
  <a href="#set-up-your-iphone"><img alt="iPhone" src="https://img.shields.io/badge/iPhone-18181B"></a>
  <a href="#set-up-your-mac"><img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-18181B"></a>
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/License-MIT-247A45"></a>
</p>

<p align="center">
  <img src="docs/images/iphone-recording.png" width="23%" alt="A recording on the iPhone with its summary, decisions and to-dos">
  <img src="docs/images/mac-recordings.png" width="75%" alt="Mac Recordings showing the same library with summary, to-dos, notes and transcript">
  <br>
  <sub>One library through iCloud Drive, with sample recordings.</sub>
</p>

**[Join Open Pocket Beta on TestFlight](https://testflight.apple.com/join/qkq1GB2v)** on iPhone or Mac. Use the same invitation on both devices. This page describes the newest code. The public beta can be a step behind it.

You need a Pocket recorder that you’ve already activated with the official Pocket app. Open Pocket is an independent, unofficial project. Keep your original recordings while you try the beta.

[Start on iPhone](#set-up-your-iphone) · [Set up a Mac](#set-up-your-mac) · [Transcripts](#transcripts) · [Summaries and to-dos](#summaries-and-to-dos) · [Obsidian, Claude and ChatGPT](#take-your-recordings-along) · [iCloud](#icloud-drive) · [Troubleshooting](#troubleshooting) · [Build from source](#build-from-source)

## What you can do

- **Recordings arrive by themselves** over Bluetooth, on iPhone and on Mac. On the iPhone the app can stay closed.
- **Transcripts from apps you already use.** [Hex](https://anoma.ly/hex/) on your Mac transcribes every recording, free and without a cloud. Or use a shortcut, any other app, or a cloud provider with your own key.
- **Find what was said.** Search every title, transcript, summary and note. Tap a line to hear it.
- **Make it right once.** Name a speaker, correct a line, or fix a word in every recording and every new one.
- **Summaries your way**, in a style you choose or describe, with to-dos for Apple Reminders.
- **Take it all along.** Every recording as a Markdown note in Obsidian or any folder. On the Mac, ask Claude or ChatGPT about your recordings.
- **Record from anywhere.** Start your Pocket from the Lock Screen, Control Center, Siri, Shortcuts or Apple Watch, or from the Mac. A notification asks if it is still running hours later.
- **[Dictate on your Mac](docs/images/mac-dictate.png)** with the Pocket’s side button and your dictation app. If you like, [one more press sends the text](mac/README.md#more-with-the-button), and two quick ones save a thought.
- **Tap your Pocket** to run [shortcuts, apps and media keys](docs/images/mac-gestures.png).

You can record, listen, search and take notes without an AI account. Open Pocket has no subscription and no server. Providers and apps you add may charge for use.

## Set up your iPhone

1. **Release the Bluetooth connection.** Check that your recorder works in the official Pocket app, then close that app and disconnect any other device using the recorder. Pocket connects to one device at a time.
2. **Sign in.** Install Open Pocket from TestFlight and open it. Tap **Sign in to Pocket** and use the account you set up your Pocket with.
3. **Connect.** Press the recorder’s button to wake it and allow Bluetooth. Open Pocket finds it by itself: tap **Connect**. Once it’s connected, **Recordings** opens.
4. **Make your first recording.** Tap **Record**, or press the button on your Pocket. Stop it, and it appears in the list and is saved to your iPhone. Open it to play it, add a note or get a transcript.

From then on new recordings arrive by themselves whenever your Pocket is near, also while Open Pocket is closed and the iPhone is locked. Only when you swipe the app away in the app switcher do they wait until you open it again.

**Record from anywhere.** On an iPhone with iOS 18 or later, add the control **Record with Pocket** to the Lock Screen, Control Center or the Action button, or say “Record with Open Pocket”. With watchOS 26 or later it also works on Apple Watch. **Settings → Record without opening the app** shows how.

## Set up your Mac

You need macOS 14 or later. Install the Mac app from the [TestFlight invitation](https://testflight.apple.com/join/qkq1GB2v). Its setup runs entirely on the Mac, with a drawing for each step. You don’t need the iPhone app.

For your recordings, two steps are enough:

1. **Sign in.** Click **Sign in to Pocket** and use the account that activated your recorder. Your browser opens; the Mac uses that account’s key, so the official Pocket app keeps working. Under **Other ways to add the key** you can instead:
   - **Pair my Pocket** after a hardware reset (triple-click the side button, then hold it until the red blinking stops). The Mac gives it a new key. The official Pocket app then can’t connect until you pair the recorder there again.
   - **Paste key** from Open Pocket on iPhone (**Settings → Open Pocket for Mac → Copy key**) or another Mac.

   With iCloud Keychain on, the TestFlight apps share the key your recorder accepted: your other Macs and your iPhone (same Apple Account) pick it up by themselves. Anyone with this key can connect to your recorder.
2. **Connect.** Allow Bluetooth and press the Pocket’s button once if it’s asleep. It talks to one device at a time: close the official Pocket app. If your iPhone has Open Pocket, turn on **Share Pocket with my Mac** in its settings, then close it.

Now choose **I only want my recordings**, or **Set up dictation** for three more steps:

3. **Install Pocket Mic.** When you’re off any calls, click **Copy command & open Terminal**, press **⌘V**, then Return, and enter your Mac password when macOS asks. Sound stops for a few seconds, and the step turns green. **Or let an AI agent do it** has a prompt for an agent that can run commands on your Mac. [See the setup screen and instructions for older builds](mac/README.md#install-pocket-mic).
4. **Choose your dictation app.** If you have none, get [Hex](mac/README.md#hex). It’s free. Click **Turn it on in Hex**, and Open Pocket tells Hex when to listen to your Pocket, without a hotkey. For other apps such as OpenWhispr, Wispr Flow or Superwhisper, set the same hotkey and hotkey style as in the app, and set the app’s microphone to **System default**. Open Pocket switches to Pocket Mic while you speak and switches back afterward. **Settings → Microphone** chooses which mic it returns to.
5. **Allow Accessibility.** Click **Open System Settings** and enable **Open Pocket** under **Privacy & Security → Accessibility** (on macOS 27: **Device Control and Data Access**, listed as **OpenPocket**) so it can press your dictation hotkey. With Hex this is optional: only gesture actions that press keys (slides, media, meeting mute) and sending a dictation with one more press need it, so you can **Skip** it.

**Try it.** Put the side switch in **Normal** mode. Click in a blank note, press the Pocket’s side button, speak, then press again. Your dictation app should type into the note.

### Use gestures

Switch to **Call** mode and turn on **Gestures**. Tap the back twice for play/pause or three times for the next track. In **Set up actions**, add a preset for media, slides in Keynote and PowerPoint, or Zoom, Teams and Slack calls. You can also give each app its own actions. A quiet tick and a short label confirm each action. **Teach your taps** makes it recognize them more often.

**While gestures are on, Pocket records audio and keeps that recording on the recorder.** Turn gestures off when you’re done. See the [Mac guide](mac/README.md) for calibration, shortcuts and differences between builds.

## Transcripts

Open Pocket doesn’t transcribe anything itself. It hands the audio to the app or service you choose and takes the text back.

| With | How | Audio goes to |
| --- | --- | --- |
| **Hex on your Mac** | In Open Pocket on the Mac, open **Recordings** and turn on **Transcribe with Hex**. Every recording gets a transcript, free. With [iCloud sync](#icloud-drive) the text also appears on your iPhone. | Nobody. Hex works offline. |
| **Shortcuts on iPhone** | Three actions: **Get Recording** (Open Pocket), **Transcribe Audio** (Apple) or any other app’s action, **Save Transcript** (Open Pocket). Run it yourself or every evening with an automation. | The app whose action you use. |
| **Any other app** | In a recording, choose **Use another app**: share the audio, then paste the text or pick the file. Times and names in subtitle files are kept. | The app you share it with. |
| **A cloud provider** | On iPhone, **Settings → Transcription → Cloud provider**. Choose OpenAI, Deepgram, AssemblyAI, ElevenLabs or Groq and save your API key. | That provider, billed to your account. A ChatGPT subscription doesn’t cover it. |

**Transcribe automatically** with a cloud provider is off until you confirm it. It can work through a backlog and each request can cost money, so check the count first. Recordings that come from iCloud are left out when your Mac already transcribes them.

Deepgram, AssemblyAI and ElevenLabs can tell speakers apart. Tap **Who is this?** once, and the name appears in the whole transcript.

<details>
<summary>File limits, retries and billing</summary>

Open Pocket accepts recordings of up to 500 MB, or 25 MB (about 1 hour 40 minutes) with Groq. AssemblyAI and ElevenLabs also have a 10-hour limit. OpenAI takes 25 MB at a time, so the app cuts a longer recording at pauses and puts the text together again.

Saving a key may check access and retrieve models. It doesn’t upload audio. Resume an interrupted AssemblyAI job when offered. Retrying a request can incur a second charge. Cancelling locally or removing a key may leave work, charges or data with the provider. See the pricing and privacy links in Settings.

</details>

## Summaries and to-dos

On iPhone, connect ChatGPT, OpenAI, Claude or OpenRouter in **Settings → Summaries**. Then a tap in a recording writes its title, summary and to-dos, or turn on **Summarize automatically**. Only the text is sent. ChatGPT uses your plan’s limits, the others use API billing or credits.

Pick a summary style there, or describe your own. Long recordings get longer summaries. Add a to-do to Apple Reminders with a tap, or all new ones by themselves in **Settings → Export**.

## Take your recordings along

- **Obsidian or any folder.** Choose it in **Settings → Export** on iPhone or in the Mac’s settings. Every recording becomes one Markdown file with the summary, to-dos, your notes and the transcript, with the audio beside it if you like. Notes you edit, move or delete stay the way you left them.
- **Claude and ChatGPT, on the Mac.** Turn on **Settings → Claude and ChatGPT → Let them read your recordings** and connect the app. Then ask it something like “What did we agree on yesterday?”. They can read titles, summaries, notes and transcripts while Open Pocket is open, and can’t change anything. What they read goes to Anthropic or OpenAI, like everything you type there. Claude Code, Codex and other apps can connect too.

## iCloud Drive

1. Enable iCloud Drive on both devices with the same Apple Account.
2. On iPhone, turn on **Settings → iCloud sync** and confirm copying your library. It’s off by default.
3. Open **Recordings** in the Mac’s TestFlight app. Both now share one library. Audio downloads when you press play.

You can also browse **iCloud Drive → Open Pocket** in Files or Finder, where every recording has a folder with the MP3 and its texts. Edit in the app: changes to the exported text files aren’t imported. The files are [described here](docs/library-format.md).

**Deleting** a recording deletes it on all your devices and on the Pocket the next time it connects. You can also delete only the audio and keep the text. Deleting a file in Files or Finder isn’t the same: your iPhone keeps its own copy and can add it again. Turning sync off keeps every copy.

The Mac app you can download outside TestFlight has no iCloud access. It keeps its own library on that Mac.

## Troubleshooting

| Problem | What to try |
| --- | --- |
| Pocket doesn’t answer | Close the official app, disconnect the other device, wake the recorder and retry. On iPhone use **Settings → ⋯ → Reconnect**. |
| Pocket sign-in fails | On iPhone, under **Advanced connection**, try **Personal API key** from Pocket’s **Settings → Developer → API Keys**, or **Device key** if you already have the 16-character key. On Mac, if the recorder rejects your account’s key, it was paired with another key: paste that key, or reset the recorder and use **Pair my Pocket** under **Other ways to add the key**. To replace a key later, use the **Key** menu in **Settings → Recorder**. |
| **Open Pocket for Mac** is missing on iPhone | Connect and verify the recorder first. The row appears under the recorder card after Pocket accepts your key. |
| The Pocket Mic step stays gray after a restart | A Finder alias survives restarts. The [Pocket Mic installer](mac/README.md#repair-pocket-mic) can replace it and check the device. |
| The button starts recording but no text appears | The **Dictate** page says what is missing. With Hex on the Mac, **Copy the text** there [gets back what you said](mac/README.md#when-nothing-was-typed). Then check **Normal** mode, the hotkey style and **System default** input. [Test dictation](mac/README.md#test-dictation). |
| New recordings don’t arrive | Pocket talks to one device at a time. Close the official app. If iPhone and Mac both use it, turn on **Settings → Share Pocket with my Mac** on iPhone. On the Mac, the card above the list says what it is waiting for. |
| The Mac doesn’t get the Pocket | With **Settings → Share Pocket with my Mac** on, the iPhone lets go within seconds after you leave Open Pocket. If the Mac still waits, close the official app on the iPhone, then open Open Pocket there and leave it again. |
| The Mac doesn’t show iPhone recordings | Use the TestFlight build, check both Apple Accounts and open the info button beside **iCloud sync** on iPhone to run **Sync now**. |
| Hex doesn’t transcribe | Hex has to be open and have a speech model. If you dictate with Hex, your dictation always goes first and the recordings follow. |
| Claude or ChatGPT can’t find Open Pocket | Open Pocket has to be open on this Mac. In its **Settings → Claude and ChatGPT**, use **Add to Claude again** or **Show the steps again**. |

Still stuck? Use TestFlight feedback or email [hi@arminayat.com](mailto:hi@arminayat.com). Include your platform, build and the step that failed. On iPhone, **Settings → Debug** can export a diagnostic report. Review it before sharing and leave out keys, account details and private recordings.

### Frequently asked questions

**Can I use the Pocket with my iPhone and my Mac?** Yes. It talks to one at a time, so with **Share Pocket with my Mac** on, the iPhone looks for new recordings about every 15 minutes and then lets go. The Mac lets go when you lock it. To hand it over right away, right-click the Mac’s menu-bar icon and choose **Release Pocket for iPhone**.

**Will I lose my downloads if I forget the recorder?** No. **Disconnect** releases Bluetooth. **Forget this recorder** also removes the saved connection, so you’ll need to set it up again. Both leave saved recordings on the iPhone.

**Where are my accidental presses?** In **Short and empty** at the end of the list: recordings under 4 seconds, without a word, or made while Pocket was your Mac’s microphone. You can delete them all at once.

**Can I use Android?** This repository includes apps for iPhone and Mac and a Python CLI for macOS. There’s no Android app.

## Build from source

Clone [arminayat/open-pocket](https://github.com/arminayat/open-pocket) and follow the guide for your platform.

- [iPhone development and checks](docs/development.md) — Expo, TypeScript, Swift modules and a signed development build.
- [Mac build and offline checks](mac/README.md#build-and-run) — SwiftUI, Swift Package Manager and the [Pocket Mic driver](driver).
- [Command-line tools](cli/README.md) — the Python `pocket` CLI for macOS.
- [iPhone TestFlight releases](docs/testflight.md) · [Mac distribution and signing](docs/mac-release.md)

## Privacy and license

Open Pocket stores device credentials in Keychain. Signing in to Pocket, on iPhone or Mac, doesn’t upload recordings. Recordings and texts only leave your devices through services you turn on. Your dictation app handles live audio under its own privacy terms. Read the [privacy notice](docs/privacy.md) before enabling cloud features. Only record, share or upload material you’re authorized to process.

[MIT license](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md). The recorder protocol work builds on Shah Baig’s [Pocket Libre](https://github.com/shahcolate/pocket-libre/tree/42fad3b838b9507f25c6544875e2f4c8b07db763). Pocket Mic uses [libASPL](driver/third_party/libASPL).

### Disclaimer

Open Pocket is an independent, non-commercial project. It has no affiliation with, endorsement from or support from Open Vision Engineering, Inc. Pocket and related names belong to their owners. Open Pocket uses no Pocket logos, app code, firmware or assets. It doesn’t activate recorders or modify firmware. It deletes a recording from the device only when you delete that recording in Open Pocket.

The software is experimental and provided “as is” under the MIT license. Using it may conflict with Pocket’s terms and could affect your account or vendor support. You’re responsible for complying with applicable recording and consent laws.
