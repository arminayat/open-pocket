# App overview

**Open Pocket** is an independent iPhone app and Mac app for owners of an already-activated Pocket recorder. Both bring recordings over from the recorder, share one library through the person's own iCloud Drive, and let them listen, search, correct, summarize, export and delete. The Mac app also turns the recorder into a dictation microphone and a tap remote.

People see "Open Pocket". The repository, code identifiers, bundle IDs and the client names sent to Pocket, ChatGPT and OpenRouter stay `OpenPocket`.

## Decisions by the maintainer

- **Transcription is connected, not built.** No speech recognition of our own, no floating dictation pill, no built-in dictation. Text comes from Hex on the Mac, from Shortcuts or any other app (share, paste, file), or from a cloud provider with the person's own key.
- **Where our part of dictation ends** (24 December 2026). Look at what Hex and the other dictation apps do before adding anything to it.
  - *Ours:* the Pocket, its button, the connection, the sound until the dictation app has it, what happens when it doesn't get there, and recordings.
  - *Theirs, so never built here:* everything about the words, which is recognition, names and word lists, clean-up, live text, spoken commands such as "cancel" or "send", pasting and pasting again, showing past dictations and settings per app. Also noise removal, and their own tones for start, stop and errors.
  - Left out for this reason: sending the sound straight into Hex without Pocket Mic (its `/streams` API). It works, but Open Pocket would then have to paste, keep a history and do without Hex's clean-up.
  - Close to the line, and why they stay: **Send it, too** (Hex's own automatic Return, its lab "YOLO mode", never applies to a dictation that its API started, and the Pocket's all are) and **Types into** (Hex's lab "Return to app" only goes back to where the dictation began).
  - Removed for this reason on 24 December 2026: **Recent dictations** and **Copy last dictation**. Hex has both, in its history, its lab "Recent dictations" and its Paste Last.
- **Best-in-class UX on every feature:** understandable without explanation, one click where possible, a clear message when something can't work.
- **Offered but not approved** (December 2026), so not built: importing audio that isn't from the Pocket, and recording Mac meetings with headphones.
- No app backend, analytics, subscription or account of its own. No firmware changes and no factory activation.

## Both apps

- **Recordings arrive by themselves** over Bluetooth. Nothing is asked per recording.
- **Transcripts** with times and speakers where the source has them. Tap or click a line to hear it, correct it, name a speaker, or fix a word in every recording and every new one.
- **Search** in titles, speakers, summaries, notes and transcripts, with the matching lines.
- **Short and empty** recordings and dictations are kept out of the list, and can be deleted together.
- **Deleting** removes a recording from every device, iCloud and the recorder. "Delete audio, keep text" is the other choice.
- **Start and stop** the recorder from the app. "Still recording?" asks after two hours (1, 2, 3, 4, 8 hours or never).
- **Export** of every recording as a Markdown note into Obsidian or any folder, and to-dos into Apple Reminders.

## iPhone only

- Fetches recordings while the app is closed, and lets go of the recorder in between when it is shared with a Mac.
- Control for Control Center, Lock Screen, Action button and Apple Watch, a Live Activity while recording, Siri and Shortcuts actions, including "Get Recording" and "Save Transcript" for a transcription shortcut.
- Cloud transcription (OpenAI, Deepgram, AssemblyAI, ElevenLabs, Groq) and AI titles, summaries and to-dos (ChatGPT plan, OpenAI, Anthropic, OpenRouter), each with the person's own account, by hand or automatically. Summary styles, including one's own words.

## Mac only

- **Transcribe with Hex:** every recording without a transcript goes through the running Hex app, offline.
- **Claude, ChatGPT and other assistants** can read the library through a local, read-only MCP server that is off by default.
- **Dictate** with the side button into the person's dictation app through the Pocket Mic driver. What that app didn't get is kept, and Hex can still make text of it.
- **More with the button**, each off until switched on: one more press sends what was typed (Return), and two quick presses save a thought, which is a recording that comes with its words (needs Hex). One chosen app can always get the text. **The thought can’t work as built:** the Pocket uses two quick presses [itself](03-architecture-and-tools.md#the-recorder). It needs another trigger or has to go.
- **Gestures** (taps and swipes on the case) that run actions, hand-off to the iPhone, battery warnings, and the menu-bar menu.
- **Setup without an iPhone**, in two parts: signing in and connecting is all that recordings need; Pocket Mic, the dictation app and Accessibility are for people who want to dictate. **Pair a reset Pocket** gives a hardware-reset recorder a new random key; the official app then can't connect until it is paired there again.

Two variants: the sandboxed TestFlight build shares the library through iCloud Drive. The Developer ID and local builds keep a library of their own on that Mac.

## Keys

The recorder answers one key. It is derived from the Pocket account (sign-in in the browser or a Pocket API key), pasted, or made when pairing. A key counts only after the recorder accepted it; then it is saved in the Keychain and shared through iCloud Keychain with the person's other devices (iPhone and TestFlight builds). Pocket's own tokens are never stored.

## What has been seen working

- **iPhone with a recorder** (22 October 2026, firmware 1.8): sign-in, the derived key, device information, listing recordings.
- **Mac with a recorder** (19 November and 18 December 2026): dictation through OpenWhispr and through Hex, gestures, calibration, and Accessibility in a TestFlight build.
- **Sound into Pocket Mic** (24 December 2026): a computer voice arrived in full, from the local build and from a sandboxed copy. No recorder and no dictation app took part.
- **Without a recorder** (24 December 2026): everything else, with simulated recorders, sample libraries, an iPhone simulator, a test window of the Mac app, and real clients of Claude Code and Codex.

**Never tried with a real recorder:** the iPhone's new setup, arriving in the background, the controls, starting and stopping from the app, deleting on the recorder, sharing between iPhone and Mac, downloading on the Mac, dictation with the new player, and sending with one more press. See [what to verify on hardware](../development.md#what-to-verify-on-hardware) and [Mac: not yet verified](../mac-release.md#not-yet-verified). A connection that dropped after 30 to 40 seconds (9 December) may or may not be cured by opening it like the vendor's app does.
