# Pocket export

Writes recordings as Markdown notes into a folder the person picks, such as an Obsidian vault, and adds to-dos to Apple Reminders. `src/contexts/export-context.tsx` decides what to write and when; this module does the writing.

The files in `ios/Shared/` have no iOS parts. The Mac app uses the same ones through a symlink, so a note looks the same whichever device wrote it.

## Notes

- One note per recording, named `2026-12-24 09.12 Launch.md`. In an Obsidian vault (a folder with `.obsidian` in it) they go into its folder `Open Pocket`. With **Include the audio** on, the MP3 lies in `Audio/` next to them.
- A note begins with properties: title, date, length, speakers, a link to the recording, and a checksum of everything else in the note. The link is how the note of a recording is found again, whatever it is called and whichever device wrote it.
- **A person's changes win.** When the checksum no longer fits, somebody edited the note, and it is left alone (`edited`). So is one that was moved or deleted after this device had written it (`gone`).
- Access to the folder survives restarts through a bookmark, which only works on the device it was made on.

## Reminders

- To-dos come from the end of a summary (`SummaryText.split`).
- Each reminder carries the link `openpocket://recordings/<id>`. Reminders with that link and the same words count as added already, finished ones included, so nothing is added twice.
- Asking for Reminders needs `NSRemindersFullAccessUsageDescription`, and on the Mac also the calendars entitlement.

## Checks

`npm run test:export-native` writes notes into a temporary folder. It doesn't touch Reminders.
