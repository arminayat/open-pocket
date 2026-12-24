# Design system

Quiet, typographic, one thing to do at a time. Instrument Serif for titles, the system's or Inter text for everything else, neutral surfaces, colour only where it means something. Both apps use the same words for the same thing.

## Words

- Short sentences that say what happens for the person, not how it works. Settings rows have a title and one line of explanation or status.
- A message says what is wrong and what to do. A button says what it does ("Get them", "Fix it everywhere"), not "OK".
- Say where data goes before it goes there: which provider, whether it costs, that it leaves the device.
- Say "transcribed by" and "written by" with the app's or provider's name, never a model's technical name.
- The same switch has the same name everywhere, for example **Transcribe with Hex**, **Export**, **Still recording?**.
- Nothing technical in everyday places. Details belong in Debug.
- Ask before something is lost: replacing a transcript, removing a key, forgetting the recorder, deleting. Say what is lost, and what comes instead.
- A tick or green means that something is done. A to-do that only went to Reminders isn't, so it gets a grey list symbol; a recording that simply is there gets nothing.

## iPhone

- Native tabs and stacks with large titles (`TabStack`). No titles inside the content.
- **Lists:** `Section` with HeroUI `ListGroup` rows, iOS style: title, one line below, one control at the end (switch, ⓘ, chevron). Larger settings get their own page. Descriptions that need more go behind ⓘ (`LearnMore`).
- **Recorder bar and card** show the device in its colour (`PocketDevice`, drawn as SVG; grey, blue or pink from the recorder's name) with the one action that makes sense now.
- **A recording's page:** player on the background, then cards for Summary, Notes and Transcript. Actions in cards are `ActionButton`s (small, secondary, icon and label) or one icon at the card's top right. No primary buttons there.
- **Transcript:** time, speaker in a colour of their own, text. The line being heard is marked. "Who is this?" stands next to an unnamed speaker once.
- **Sheets** (`sheet.tsx`, HeroUI `BottomSheet` with `@gorhom/bottom-sheet`): title, one lead sentence, then steps, points or choices, and one row of buttons at the bottom (secondary left, primary right, or a single Done). They are as tall as their content and scroll when it doesn't fit, with larger text or on a small iPhone. Editors are full page sheets with Cancel and Save, and never lose text to a swipe.
- **Very large text:** rows grow, the recorder bar stacks, titles get up to three lines, `ActionButton` texts grow by at most 30%.
- Errors of the recorder appear as one native alert. Everything else is said where it happened.
- Keys are masked with an eye to reveal them, in Menlo.

## Mac

- `Theme.swift` has the tokens (`Palette`, `Typeface.serif`), `Components.swift` the parts: `Page`, `Card`, `RowGroup` and `Row`, `Switch`, `SelectBox`, `MoreMenu`, `Notice` (says what is wrong, with the button that solves it), primary, secondary and small buttons. Use them before drawing something new.
- Window from 900×620. Sidebar with four pages, battery and connection at its foot.
- **Recordings** has a list on the left and the page on the right, with the player at its bottom. A row's context menu and the page's ⋯ are the same.
- **Editing happens in place.** Leaving a field saves, Esc throws away, ⌘Z undoes.
- **Setup** fills the window: progress segments on top, text on the left, a drawing on the right, one primary button at the bottom right.
- **Drawings** are isometric line drawings (`Isometric`, `IsoDrawing`, `Illustrations`): one stroke width, tones instead of hues, dashed outlines for what is missing, and orange only for what is live or was just done.
- A gesture shows a small label at the top of the screen for 1.4 seconds, with a quiet tick.
- **Sounds** are the Mac's own, played quietly: Tink for "it ran" and "talk now, your thought is being recorded", Pop for "sent", Basso for "failed". The dictation app has tones for start, stop and errors, so dictating adds none.
- **Ways to press the button** are drawn, not only described: an orange dot is a press, grey bars are talking (`PressPattern`).
- Who dictates looks at another app, so what they must know comes as a notification, too. It has the button that helps and goes away once it no longer matters. A title says what happened, the text why and what to do.
- Orange means attention (low battery, something missing), green means done or connected, red means recording or deleting.

## App icon

A dashed, oversized Instrument Serif "P" on white, made by `scripts/app-icon.swift` (`npm run icon`). It echoes the official app's icon on purpose; check the trademark risk again before a public App Store release.
