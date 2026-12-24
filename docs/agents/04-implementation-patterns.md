# Implementation patterns

## Everywhere

- Small modules with typed boundaries, files under about 500 lines, no abstraction before a second use. Extend the owner of a behaviour instead of adding state next to it.
- Rules are pure functions without React, SwiftUI or Bluetooth, so checks can run them. Owners inject storage, transport and time.
- **Both apps follow the same rules.** Change the TypeScript, the Swift and [the library format](../library-format.md) together, and keep the wording of both apps the same.
- **Errors are for people:** fixed sentences that say what to do. Never show a provider's or the recorder's raw answer; `PocketError.detail` is for the Debug log only. Diagnostics take only allow-listed fields; register secrets before they can appear in an error. No key, token, address with a secret, or recording in a log.
- Automatic work is quiet: it shares the lock and the busy state with what people start, logs its failures, and tries again later by itself where that costs nothing.

## Recorder

- Subscribe before writing, one command at a time, and give every write and answer a deadline.
- **Never send "start" twice.** Look at the state first, and treat a start while something records as "it is recording".
- A file counts only when its size, the end signal and repeated packets add up. Write to a temporary file, then rename. Delete half a file.
- A new key is a candidate until the recorder accepts it. A rejection restores the previous one.
- A person's disconnect is final until they connect again. A link that went silent is closed before the next try.
- Never delete on the recorder without the deletion being recorded first. Never conclude from a missing file that somebody deleted it.

## Saving

- Indexes are numbered snapshots: write a new one, rename it, then remove older ones. **Use `moveSync` and `copySync`**: since Expo 57 `move()` and `copy()` return before they are done, and the older snapshot was deleted too early.
- Save first, then show. A note's edit carries the revision it started from; when a newer one arrived from another device, the person decides.
- Every edit is a new version, and so is undoing it. Newest `updatedAt` wins. A first transcript and a first automatic summary carry the recording's start instead of now, so they never win over something a person made on another device in the meantime.
- A result that couldn't be saved stays in memory with a way to save it again, and is never paid for twice.

## Paid requests

- Ask before the first upload to a provider, and once more for automatic work. Never repeat a request that may have been billed; resume a known job by reading it.
- Allow-listed addresses, no redirects, limited answers. Keys stay in the Keychain and in closures, never in React state.

## iPhone

- Uniwind classes and HeroUI Native components. Font scaling stays on; `useLargeText()` stacks what no longer fits beside each other. Take `Button` from `components/button.tsx`, never from HeroUI: its label shrinks to fit at large text sizes instead of being cut off.
- `useEffectEvent` functions are called from effects only. AppState goes active, inactive, background.
- `HeroUINativeProvider` is the innermost root provider, because sheets and menus render there.
- A sheet opens only when `visible` changes from false to true, and never above a page that is itself a sheet; there, use `EditorSheet` or go back first. `sheet.tsx` replaces a closed one when the window changes size, or it peeks in after a foldable iPhone was turned.
- Whatever somebody writes belongs in an `EditorSheet`. Links arrive at any time and pass `app/+native-intent.tsx`, which asks the open editor first. A page for one recording is keyed by its id, because a link can change the id of the page that is open.
- Symbols are `Icon`s, which VoiceOver skips, so icon-only buttons need an `accessibilityLabel`. Texts that change by themselves use `accessibilityLiveRegion="polite"`.
- Hermes has no Unicode property classes in regular expressions. `İ` changes its length in lower case; compare with the helpers in `corrections.ts`.

## Mac

- Local view state lives in `Box` with `@StateObject`. Stores are main-thread `ObservableObject`s; only their async methods are `@MainActor`.
- An `async` method that isn't `@MainActor` runs off the main thread, also when the main thread calls it. Mark every one that touches the app's state.
- What a controller needs from the recorder, other apps and the Mac goes through its `Hooks` (`DictationController`, `HexQueue`, `PocketDownloads`, `Thoughts`), waiting and the time included. Checks put stand-ins there.
- Play into a chosen device with `DeviceOutput`, never with `AVAudioEngine`.
- `@Published` announces before the value changes. Use `.receive(on: RunLoop.main)` to read the new one.
- Things people click are `Button`s, or VoiceOver and the keyboard can't reach them. A double-click is `NSApp.currentEvent?.clickCount`.
- `.onOpenURL` belongs on the view of the `Window` scene; an own Apple Event handler left the app without a window.
- Stores have `applyPreview(...)` for `--snapshot`. `ImageRenderer` can't draw AppKit controls, so `\.isSnapshot` picks a stand-in.
- Never look for a word with Foundation’s `range(of:options: .caseInsensitive)`: it takes “ß” for “ss”, and in Swift’s own strings a single “s” with the next character for “ß”. `WordCorrections` shows how.
- Reading and writing the library happens on one background queue; `LibraryWriter` is the only code that changes the folder, and it never overwrites a file.

## Checks

- `mac/Tests` is one program with a `check()` helper; add a function and call it from `Checks.swift`. `run.sh dictation thoughts` runs only those parts. Two runs at once disturb each other, because they share their settings by the program's name. `FakePocket.swift` is the recorder for the Mac and for `pocket-recorder`.
- Synthetic data only: no accounts, uploads, billing, live sign-in or real recordings. Example names stay neutral, because the repository is public.
