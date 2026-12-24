# The library in iCloud Drive

Open Pocket on iPhone and on Mac share one library: plain files in **iCloud Drive › Open Pocket**. This page describes them, for anyone who changes either app or wants to read the files with something else.

The rules live in code twice, and both sides have to agree: [`src/lib/icloud`](../src/lib/icloud) on iPhone and [`mac/Sources/OpenPocket/Recordings`](../mac/Sources/OpenPocket/Recordings) on Mac. Where this page and the code differ, the code is right.

## Folders

```
Open Pocket/                                   the container's Documents folder
  2026-12-24/                                  a folder per day
    09.12 – Launch date and packaging/         one per recording: start time, then the title once there is one
      audio.mp3
      recording.json
      lines-<sha256>.json      lines-<sha256>.txt
      summary-<sha256>.json    summary-<sha256>.md
      note-<sha256>.json       note-<sha256>.md
```

- Folder names are for people and can hold almost anything, emoji included: at most 200 bytes per level, no `/`, `\`, `:` or control characters, no dot at the start and no space at either end. Day and time are local to the device that made the folder. ` (3f9a1c)`, the start of the audio checksum, is added when another recording started in the same minute, and iCloud itself may add ` 2`.
- **A recording is identified by the checksum of its audio**, which is in `recording.json`, never by its folder's name. A person can rename a folder and nothing breaks; the iPhone only renames folders that still have a name Open Pocket gave.
- Two folders with the same recording count as one. The iPhone merges them.
- The `.txt` and `.md` files are copies for reading in Files and Finder. The apps never read them back, so changes to them stay there.

## Files

Every document is a JSON object with `schema: 1`. Dates are ISO 8601 in UTC with milliseconds (`2026-12-24T08:12:30.000Z`). Documents are never changed: an edit is a new file whose name is the SHA-256 of its bytes, and the newest `updatedAt` wins.

`updatedAt` is when a person made that version, with one exception. **A recording's first transcript and its first automatic summary carry the start of the recording**, however late they are written: another device may have made one that hasn't arrived yet, perhaps with corrections in it, and that one has to win. A first transcript the person asked for counts one second more than one a provider made automatically, and one Hex made automatically counts one second less. Everything after that (transcribing again, edits, pasted text, a summary someone asked for) has the current time.

**`recording.json`**

| Field | Meaning |
| --- | --- |
| `id`, `date`, `timestamp` | The recorder's own name for it: `2026-12-24/20261224081230`, in UTC. Some firmware writes `PH` and a two-digit year instead. |
| `durationSeconds` | The length the recorder states. |
| `bytes`, `sha256` | Size and checksum of `audio.mp3`. Nothing is played or transcribed unless both match. |

**`transcript-…`** is plain text from a cloud provider: `text`, `provider`, `model`. **`lines-…`** is the same with times and speakers, or a transcript that came from Hex or another app:

| Field | Meaning |
| --- | --- |
| `text` | One line per thing said, separated by line breaks. |
| `marks` | Three whole numbers per line: start and end in milliseconds, and the number of the speaker. `-1` where it isn't known. Empty when nothing is known. |
| `speakers` | Names by number. An empty name means nobody has named that speaker yet. |
| `source`, `model` | A provider's ID, `hex` or `other`, and what it used. |

A cloud transcript with times is stored both ways, because versions before December 2026 only read `transcript-…`. Of two transcripts with the same date the one with times wins.

**`summary-…`** has `title` (at most 80 characters), `text` in Markdown, `provider` and `model`. To-dos are the list at its end, under `To-dos:`, each with its day in brackets when there is one: `- Send the photos [2026-12-26]`. Older summaries say `Action items:`.

**`note-…`** has `text` in Markdown and `revision`, a random UUID. An empty text is a note that was cleared.

Limits: 2,000,000 characters for a transcript, 100,000 for a note, 20,000 for a summary, 8 MB for a document, 2 GB for audio.

A replaced transcript is deleted a day after it was replaced, and only once the version that replaced it is uploaded. The day counts from the latest of three times: the new version’s `updatedAt` and when each of the two files was written. A first transcript says when the recording started, so its own date alone would be too early. Earlier notes and summaries stay.

## What devices tell each other

Next to the library, where Files and Finder don't show it, each device keeps one file: `devices/<its own random UUID>.json`. Only that device writes it, and not before it has read the one in iCloud: after a reinstall that one knows more.

A file that iCloud still has to fetch counts as unknown, not as empty. Until then a device goes by the last version it read, and the iPhone doesn't transcribe or summarize what other devices saved: the missing file may say that one of them does it.

| Field | Meaning |
| --- | --- |
| `name` | The device's name. |
| `transcribes`, `summarizes` | It does this for new recordings by itself, so the others leave them alone. |
| `fetches` | It brings new recordings from the recorder into the library by itself. |
| `usesPocket` | A Mac that is set up with the recorder and may need it at any time, for dictation or gestures. The iPhone then lets go of it between visits, unless the person chose otherwise there. |
| `dictations` | Recordings the Pocket made while it was the Mac's microphone. |
| `deletions` | What was deleted: `id`, `deletedAt`, and `keepText` when only the audio went. |
| `corrections` | Words to correct in every new transcript: `wrong`, `right` (`null` when removed) and `updatedAt`. |

A device that hasn't written for 21 days no longer counts as doing one of these jobs. What it deleted and corrected still applies.

## Deleting

1. The device records the deletion in its own file first.
2. It deletes the recording's files. Anything else in the folder stays, and so does the folder then.
3. Every other device does the same when it sees the record, and whichever device next connects to the Pocket deletes the recording there.

"Delete everything" wins over "Delete audio, keep text". Deletions are remembered for a year, so a device that was away can't bring a recording back. **A missing file alone never means it was deleted**: iCloud may not have fetched it yet.

## Changing the format

- Versions before December 2026 refuse a `transcript`, `summary`, `note` or `recording.json` with unknown fields, and ignore files whose names they don't know. So new information goes into a new kind of file, not into those.
- `lines` and device files may get more fields; readers ignore the ones they don't know.
- Change the iPhone, the Mac and this page together, and run `npm test` and `bash mac/Tests/run.sh`.
