# Folder structure

## iPhone

- `src/app`: screens. A tab is a folder with `_layout.tsx` and `index.tsx`; pushed pages lie beside it.
- `src/components`: what several screens share (`screen`, `sheet`, `action-button`, `icon`, `settings-parts`, `tab-stack`) and single settings rows. Folders per topic: `recordings`, `transcript`, `transcription` (its settings), `summary`, `export`.
- `src/contexts`: owners of state that joins the rules with React: recorder (`pocket-context`, `recorder-service`, `shortcuts`), player, transcription, AI, notes, iCloud, export, shared deletions and corrections (`shared-records`), ChatGPT, theme.
- `src/lib`: rules without React.
  - `pocket`: protocol, connection, transfers, deletions, what counts as clutter, status texts.
  - `transcription`: providers, engine, lines and times, corrections, importing other apps' text.
  - `ai`, `export`, `notes`, `account`, `chatgpt`, `icloud` (the library), `audio` (loudness and pauses in MP3), `search.ts`.
- `src/storage`: Keychain records and the indexes in `Documents`.
- `modules/<name>`: native Swift with `ios/`, a typed `index.ts` and `tests/`. Files both apps use lie in `ios/Shared`.
- `plugins`: lasting native configuration. `ios/` is generated.
- `tests`: Node tests with made-up data.

## Mac

- `mac/Sources/OpenPocket`
  - `Pocket`: Bluetooth, keys, sign-in, downloads, recording state, hand-off, battery and "Still recording?".
  - `Recordings`: the library: reading, writing, search, edits, device notes, player, Hex transcripts, imports, thoughts.
  - `Dictation`: one dictation and its controller, how each app is told to listen, the sound's way (MP3, queue, device), audio devices, hotkey, Pocket Mic, Hex, history.
  - `Gestures`: detector, tapped side, rules, presets, calibration.
  - `Connect`: the address for Claude, ChatGPT and other assistants, and what they can ask.
  - `Export`: notes and Reminders.
  - `Shared`: symlinks to `modules/*/ios/Shared`. A recursive search may skip them.
  - `Views`: one file per screen or part, `Components`, `Theme`, the setup wizard, the drawings, snapshots.
  - `AppModel`, `MacApp` (another app on this Mac), `Settings`, `StatusMenu`, `Notifications`, `SystemSettings`, `Support`.
- `mac/Tests`: all checks, run by `run.sh`. `DictationDesk.swift` stands in for the Pocket, the dictation app and the Mac. `PocketMicChecks.sh` tests the installer in a temporary folder.
- `mac/Resources`: icon, font, tap samples, the installer and the extension for Claude.
- `build-app.sh` (local build), `testflight.sh`, `release.sh`, `xcode-export.sh`, and an entitlements file per variant.

## The rest

- `driver`: Pocket Mic. `cli`: the earlier Python command. `scripts`: iPhone upload and app icon.
- `README.md` and `mac/README.md` are for people who use the app. `docs/development.md`, `docs/library-format.md` and the module READMEs are for people who change it.
- `docs/testflight.md` and `docs/mac-release.md`: how to release, the texts, the build tables.
- `docs/public-beta.md` and `docs/privacy.md` are copied to a public Gist when a build goes to external testers, not before.
- `docs/images`: `iphone-recording.png` is a real screen with sample data in a drawn frame. The Mac pictures come from `--snapshot` of a built app, the two setup pictures from the TestFlight variant.
- `docs/research`: dated comparisons with sources.

Generated folders, dependencies, build output and caches are ignored by Git and ESLint.
