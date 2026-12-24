# Pages and actions

## iPhone

Two tabs, **Recordings** and **Settings**, each a native stack. The app opens Settings while no recorder is saved (setup lives there), else Recordings. `openpocket://recordings/<date>%2F<timestamp>` opens a recording, `openpocket://recordings` the list. A link that would end unsaved writing asks "Discard changes?" first.

**Recordings** (`recordings/index.tsx`)
- Recorder bar: what the Pocket is doing, transfers included, with **Record**, **Stop** or **Connect**. The first recording offers the reminder "Still recording?".
- List by local day: title, else the first words, else the time. A symbol only for what is still on the recorder or has no audio. Swipe to delete. Search in the header finds titles, words and names, and shows up to three lines per recording.
- **Short and empty** at the end opens `recordings/short.tsx` with **Delete all**.

**A recording** (`recordings/[id].tsx`)
- Header: Share (audio or text) and ⋯ with **Delete…** (everything, or audio only).
- Player, then **Summary**, **Notes** and **Transcript**. Without a transcript, getting one comes first and there is no Summary.
- Summary: written by the chosen AI provider after a confirmation, with **Rewrite** in another style; **Your own style** opens the editor right there and comes back. To-dos have a day and go to Reminders one by one or all together.
- Notes: Markdown, edited in a full-screen editor with Cancel and Save.
- Transcript preview with **Read and correct**. Without one: **Use another app** (Hex steps, share the audio, paste, choose a file) and the cloud provider, or **Connect a provider**.

**Transcript** (`recordings/transcript.tsx`, a page sheet): tap a line to hear it, hold it to edit it, tap a speaker ("Who is this?") to name them. ⋯: copy, share as text, fix a word everywhere, use another app. Correcting one word offers to fix it everywhere.

**Settings** (`settings/index.tsx`)
- Recorder: setup in two steps, **Sign in to Pocket** and **Connect your Pocket**, which searches by itself; after the first connection Recordings opens. Later a card with ⋯ (Disconnect or Reconnect, Forget this recorder, which asks first). Rows **Record without opening the app**, **Still recording?** and **Open Pocket for Mac** (shows and copies the key).
- Recordings: **Get new recordings**, **Share Pocket with my Mac** (on by itself once a Mac uses the recorder, until the person decides), **iCloud sync**.
- Transcripts: **Transcription** (apps you already use, cloud provider, corrected words), **Summaries** (provider, model, style, automatic), **Export** (folder, audio, Reminders).
- Troubleshooting: **Debug** with redacted diagnostics. The footer has the version.

**Outside the app:** the control "Record with Pocket", the Live Activity with Stop, notifications "Still recording?" with a Stop button (a tap on either opens the list with the recorder bar), Siri ("Start recording with Open Pocket"), and the Shortcuts actions Start Recording, Stop Recording, Get Recording and Save Transcript.

**Opening and leaving:** the app holds the recorder while it is open and passes it to the background service when it goes away. Cloud transcription and summaries run only while the app is open; uploads stop when it leaves. A known AssemblyAI job continues with **Resume**.

**OAuth:** Pocket and ChatGPT redirect to `http://127.0.0.1:<port>/callback`; the native relay forwards that to `openpocket://oauth/callback`. One sign-in at a time.

## Mac

**Setup** (`OnboardingView`, `OnboardingSteps`, `KeySetup`): Welcome, then **Account** and **Connect**. Now recordings have what they need, and the person chooses: **I only want my recordings** closes setup, **Set up dictation** goes on with Pocket Mic, Dictation app and Accessibility (optional with Hex), then Done. It opens on first launch and closes itself on a Mac that is already set up. Segments jump to a step; **Set up later** closes it. Account offers **Sign in to Pocket**, and under **Other ways to add the key** pairing a reset Pocket and pasting or typing a key, which is tried before it replaces a working one.

**Dictate** (`DictateView`, `DictateCards`)
- Recorder card, dictation app with **Types into** (the app in front, or one app that always gets the text), what to do now, **Your Pocket's button**, recent dictations (read from OpenWhispr or Hex).
- **Your Pocket's button** shows each way to press it: **Dictate**, **Send it, too** (one more press within two seconds of the end hits Return), **Save a thought** (two presses within a second, Hex only) and **Add thoughts to Reminders**.
- On top, when needed: what was said and not typed, with **Copy the text** (Hex writes it down, then ⌘V); why the button makes recordings for now, with the button that solves it; **Connect Hex directly** for someone who dictates with a hotkey and has Hex.
- While dictating: time, level, where the text goes, **Finish now**.
- Who only wants recordings sees the offer to set dictation up.
- A notification tells what the person can't see, because they look at another app: nothing was typed (with **Copy the text**), it's only a recording, the first words are missing, it wasn't sent, the thought is saved.

**Recordings** (`RecordingsView`, `RecordingList`, `RecordingDetailView`)
- Left: search, the recorder card (**Get them** or **Not now** the first time, **Record**, **Stop**, **Connect**, **Set up**), the switch **Transcribe with Hex**, the list by day, **Short and empty**.
- A row's context menu and the page's ⋯: copy transcript or everything, fix a word everywhere, ask Claude or ChatGPT about it, show audio in Finder, transcribe with Hex, use another app, delete.
- Page: Summary with to-dos, Notes, Transcript, player. Click a line to hear it, double-click it to edit it. ⌘Z undoes edits.

**Gestures:** last gesture with its confidence, what happened, actions and presets (any app or one app), calibration. Turned on while the Pocket records, they wait for that recording to end.

**Settings:** Recorder, Microphone and Dictation (or the offer to set it up), Gestures, Recordings, Export, Claude and ChatGPT, General, **Run setup again**.

**Menu-bar icon:** a click opens the window. The right-click menu has the status, start or stop recording, waiting recordings, copy what wasn't typed, copy last dictation, recent recordings, gestures, pause dictation and "Types into" where dictation is used, release or connect, settings and quit.

**Links:** `openpocket://recordings/<id>` from exported notes, Reminders and assistants opens the recording.

**Assistants** (MCP tools): `list_recordings`, `search_recordings`, `get_recording`. Read only, no audio.
