# iPhone TestFlight

For maintainers. The iPhone and Mac apps share one App Store Connect app, **Open Pocket Beta** ("OpenPocket" and "Open Pocket" belong to other accounts). On devices the app is called **Open Pocket**. Bundle ID `com.nestorcodecrafters.openpocket`, team G6WL4CPNV3. The Mac's side is in [mac-release.md](mac-release.md).

| Group | Who | Gets builds |
| --- | --- | --- |
| **Me** (internal) | The maintainer | As soon as Apple has processed them |
| **Beta users** (external) | Everyone with the public link, https://testflight.apple.com/join/qkq1GB2v | After Beta App Review |

## Upload a build

1. Run the [checks](development.md#local-checks).
2. Raise `expo.ios.buildNumber` in [app.json](../app.json) and commit.
3. Run `npm run ios:testflight`. The [script](../scripts/testflight.sh) prebuilds, archives and uploads a Release build with the account Xcode is signed in to. The archive stays in the ignored `build/testflight/build-<number>/`. Warnings about missing dSYMs of prebuilt frameworks don't matter.
4. Wait until Apple has processed it, then set its What to Test. The internal group has it now. A build that isn't in the list after a few minutes was refused, although Xcode said "Uploaded". App Store Connect's API has the reason under `/v1/apps/<app>/buildUploads?filter[cfBundleVersion]=<build>`.

An upload alone reaches nobody outside. Work from a clean checkout of the commit, for example a Git worktree.

## Give it to external testers

A build that does something new with the recorder goes to the internal group first and is tried with a real Pocket ([what to verify](development.md#what-to-verify-on-hardware)). Then:

1. Compare the beta description and review notes in App Store Connect with the texts below and replace them if they differ. Both platforms share them.
2. Update the public Gist when [public-beta.md](public-beta.md) or [privacy.md](privacy.md) changed: `gh gist edit e19411ea87e00624cc029ecedbf51635`. App Store Connect links to both files there ([marketing URL](https://gist.github.com/arminayat/e19411ea87e00624cc029ecedbf51635#file-public-beta-md), [privacy URL](https://gist.github.com/arminayat/e19411ea87e00624cc029ecedbf51635#file-privacy-md)). They describe what external testers have, so don't update them earlier.
3. Add the build to **Beta users** and submit it for Beta App Review.
4. Check the state again later, and write it down in the table below.

Good to know:

- Apple approves a further build of an approved version at once. The Mac's builds waited longer.
- One build per platform can be in review. A second submission fails with `ANOTHER_BUILD_IN_REVIEW`.
- After an approval, adding the build to a group returned 404 for about 50 minutes once, then worked.
- "Test iPhone and iPad Apps on Apple Silicon Macs" is off for Beta users, so Mac testers get the Mac app.
- Why a build was rejected is only shown on App Store Connect's website, not through its API.

## Texts

### Beta app description

App Store Connect still has the shorter text of 2026-11-22. Replace it with this when the features of build 11 go to external testers:

> Open Pocket is an independent, unofficial app for owners of an already-activated Pocket recorder, on iPhone and Mac.
>
> New recordings arrive by themselves over Bluetooth. Listen, search every word, name speakers and correct mistakes once. Transcripts come from an app you already use, such as Hex on your Mac, or from a cloud provider with your own API key, which may charge for usage. Turn summaries into to-dos in Apple Reminders, export everything to Obsidian or any folder, and keep it in sync through your own iCloud Drive.
>
> Mac: also use your Pocket as the microphone for the dictation app you already use, such as OpenWhispr, Wispr Flow, Superwhisper or Hex, tap the recorder to trigger shortcuts, apps and media keys, and let Claude or ChatGPT answer questions about your recordings. Requires macOS 14 or later. Dictation needs the included Pocket Mic audio driver.
>
> A compatible physical Pocket recorder is required. Open Pocket is not affiliated with or supported by the maker of Pocket.

### What to test, build 11

> iPhone beta. You need an activated Pocket recorder.
> - New recordings arrive by themselves, also while Open Pocket is closed. Record something, stop, and look a few minutes later. If you share the Pocket with a Mac, allow half an hour.
> - Record without opening the app: add the control "Record with Pocket" to Control Center or the Lock Screen (iOS 18 or later), or say "Start recording with Open Pocket". Check that your Pocket really starts and stops.
> - Transcripts from other apps: with iCloud sync on, turn on Transcribe with Hex in Open Pocket on your Mac. Or open a recording and choose Use another app.
> - In a transcript, tap a line to hear it, hold it to correct it, name a speaker, and fix a word everywhere.
> - Search for something you said, not only for titles.
> - Settings, Summaries: pick a summary style or write your own. Add a to-do to Reminders.
> - Settings, Export: write your recordings into Obsidian or any folder.
> - Delete a test recording you don't need. It should also disappear from your other devices and, at the next connection, from your Pocket. This can't be undone.
> - Still recording? asks you after two hours. You can choose one hour in Settings.
> Tell us if a recording doesn't arrive, arrives twice or has gaps, or if your Pocket drops the connection. Please don't include API keys, your Pocket key or private recordings.

### Beta App Review notes

One text for both platforms, at most 4,000 characters. App Store Connect still has the text of 2026-12-23, which says that the Mac only reads the library and that nothing is deleted on the recorder. That is right for the builds Beta users have. Replace it with this before submitting build 11 or a Mac build with the same features:

> HOW TO REVIEW WITHOUT A RECORDER
> Open Pocket is a companion app for a physical Pocket voice recorder, on iPhone and Mac. There is no Open Pocket account, so no demo account. Both apps open without signing in.
> - iPhone: Recordings is empty until a recorder is connected. Settings and all its screens can be opened and inspected.
> - Mac: a setup window opens first. "Set up later" closes it. Dictate, Recordings, Gestures and Settings can then be opened. Nothing has to be installed for this.
>
> WHAT NEEDS THE RECORDER
> Connecting, downloading, starting a recording, dictating and gestures need a Pocket already activated with its maker's app, and its owner's key. The owner signs in to Pocket in the browser (OAuth with PKCE), pastes an API key, or pastes the recorder's key. The app does not activate recorders or change firmware. It deletes a recording from the recorder only after the person deleted it in the app and confirmed that. If you need a demonstration, please use the contact details above.
>
> IPHONE
> - Background mode bluetooth-central: with "Get new recordings" on, the app connects to the person's recorder and saves new recordings, also while closed. It can be turned off in Settings.
> - The control, Siri and Shortcuts actions start and stop a recording on the recorder. The iPhone's microphone is never used.
> - Transcripts come from other apps (share, Shortcuts, paste, a file) or from the person's own account with a cloud provider. Summaries use the person's own account too. Both are off until set up, and those providers may charge. Audio or text is sent only after the person asks for it or turns on automatic processing.
> - Reminders, a folder for exported notes and iCloud sync are used only after the person turns them on. Keys are kept in the Keychain; the recorder key also in iCloud Keychain, so the person's Mac can use it.
>
> MAC
> - Pocket sign-in opens the browser. The result comes back to a temporary 127.0.0.1 address. The account ID is read once to derive the recorder's key, and the tokens are discarded.
> - Recordings are downloaded from the recorder and kept in the app's iCloud Drive folder of the same Apple Account, together with transcripts, notes and corrections.
> - Claude and ChatGPT: off until turned on. The app then answers apps on the same Mac at 127.0.0.1 (network server entitlement), read only, at an address with a secret. It can't be reached from the network. "Add to Claude" opens an extension file in the Claude app, which asks before installing it.
> - Pocket Mic is an optional audio driver, used only for dictation. The app is sandboxed and never installs it: Setup shows a command the person can run in Terminal, which opens our signed installer, and macOS asks for administrator approval.
> - Dictation works with the person's own dictation app. Accessibility is asked for only to press its hotkey, the media keys the person chooses and, if turned on, Return after a dictation. The app does not read the screen.
> - Hex is asked over its local API on 127.0.0.1 to dictate or to transcribe a recording on the Mac. Read-only access to its folder is for the address of that API, and for seeing whether a dictated text has arrived before Return is pressed.
> - Notifications are optional: low battery, a recording that has been running for long, and a dictation that wasn't typed.

## Builds

All are version 0.1.0.

| Build | Uploaded | From | What changed | Beta users |
| --- | --- | --- | --- | --- |
| 4 | 2026-11-01 | | Uploaded for internal testing only | Not possible |
| 5 | 2026-11-04 | | First external build | Approved |
| 6 | 2026-11-22 | | New name | Approved |
| 7 | 2026-12-07 | `6bff2e8` | Shows and copies the recorder key for the Mac | Approved |
| 8 | 2026-12-09 | `df9b2f1` | Tries a login the recorder ignored again on a fresh link, writes commands like the vendor's app | Approved |
| 9 | 2026-12-18 | `9f97cad` | Shares the recorder key through iCloud Keychain | Not submitted |
| 10 | 2026-12-23 | `883a848` | Local times instead of UTC, no doubled Bluetooth packets on firmware 1.8.9, opens the connection like the vendor's app | **Approved 2026-12-23, current** |
| 11 | 2026-12-24 | `b26c0a5` | Recordings arrive by themselves; start and stop from the app, Lock Screen, Siri, Shortcuts and Apple Watch; text from other apps; search, corrections, speaker names, summary styles, export, Reminders; deletes everywhere, on the recorder too | Not submitted, internal only until it was tried with a real Pocket |

**Not verified on a device with a real Pocket:** the connection changes of builds 8 to 10, everything in build 11 that talks to the recorder ([what to try](development.md#what-to-verify-on-hardware)), and the key's way to the Mac through iCloud Keychain. Three existing recordings of a Pocket contained no doubled packets, so build 10's fix for them is proven only with constructed data.
