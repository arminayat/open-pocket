# Open Pocket Privacy Notice

Effective 18 December 2026. Applies to the Open Pocket beta for iPhone and Mac, version 0.1.0.

Open Pocket is published by Nestor Code Crafters UG (haftungsbeschränkt). For privacy questions or requests, contact **hi@arminayat.com**.

## iPhone: recordings and information on your device

Open Pocket downloads recordings directly from your Pocket recorder over Bluetooth or local Wi-Fi. Audio, recording metadata, transcripts, AI summaries, and notes are saved in the app's local storage. The app has no server operated by Open Pocket for storing your recording library and no separate Open Pocket user account.

Device connection credentials, selected provider API keys, ChatGPT account registrations and tokens, and iCloud account-binding settings are stored in iOS Keychain with device-only accessibility. Once your recorder has accepted a device credential, a copy is also kept in iCloud Keychain, which Apple encrypts end to end, so Open Pocket on your Mac and your other devices signed in to the same Apple Account can use it. Pocket cloud authentication tokens are not retained; a derived device credential and account label may be retained for connecting to your recorder. Saving a key is not an audio upload. Settings › Open Pocket for Mac shows the device credential and copies it to the clipboard only when you tap Copy key; iOS manages the clipboard, which Universal Clipboard can make available to your nearby devices signed in to the same Apple Account. Some provider setup and model-list operations contact the selected provider using your credentials.

## iPhone: services you choose to use

- **Pocket account access:** signing in or looking up your recorder key contacts Pocket's authentication and account services. Direct recorder access uses the device credential.
- **Transcription:** a manual transcription request, or explicitly enabling automatic transcription for a provider, sends recording audio to the provider you select: OpenAI, Deepgram, AssemblyAI, ElevenLabs, or Groq. Provider processing, retention, and charges depend on that service and your account. Open Pocket does not automatically delete content held by those services.
- **AI titles and summaries:** a manual generation request, or enabling automatic summaries, sends completed transcript text to the AI provider you select: OpenAI/ChatGPT, Anthropic, or OpenRouter and its selected model provider. ChatGPT sign-in is separate from Pocket access and does not provide audio transcription. Provider account and privacy terms apply.
- **iCloud Drive:** sync is off by default. If enabled, it copies audio, recording metadata, completed transcripts, summaries, and saved notes into your Apple account's Open Pocket iCloud Drive folder. Other devices using that account may import those files. Sync does not include credentials, API keys, unfinished transcription jobs, or diagnostics. Earlier text revisions may remain in the cloud folder.
- **Sharing:** iOS sharing sends the files or text you select to the recipient or app you choose.

These services receive the content needed for the selected feature and ordinary network information such as your IP address. They operate under their own privacy terms and may process information in other countries. Provider privacy and pricing links are available in the app's settings. Do not enable an optional service unless you are comfortable with its handling of your content.

## Mac

Open Pocket for Mac connects to your Pocket recorder over Bluetooth. Its only internet requests go to Pocket's authentication and account services, and only when you choose Sign in to Pocket. It has no transcription or AI features of its own in this beta; if you use Hex, Hex transcribes on your Mac.

- **Pocket account access:** Sign in to Pocket opens Pocket's sign-in page in your browser. Open Pocket registers a one-time sign-in client with Pocket's authentication service and receives the result at a temporary address on your Mac (127.0.0.1), which closes when sign-in ends. It then asks Pocket's account service once for your account information, derives the recorder key from your account ID and shows your email address as the account's name. Pocket's sign-in tokens and the email address are not stored; the email address is shown until the app quits.
- **Pocket key:** the recorder key, derived when you sign in, generated when you pair a reset recorder, or pasted or typed (for example copied from Open Pocket on iPhone), is stored in the Mac's Keychain once the recorder accepts it. In the TestFlight build, a key the recorder accepted is also kept in iCloud Keychain, which Apple encrypts end to end, so Open Pocket on your iPhone and your other Macs signed in to the same Apple Account can use it; a Mac without a key picks it up from there. After Paste key saves it, Open Pocket clears the clipboard.
- **Dictation:** when you press the recorder's side button, Open Pocket switches your Mac's default input to Pocket Mic, a virtual microphone you install, streams the recorder's microphone into it, and presses your dictation app's shortcut. Your dictation app (for example OpenWhispr, Wispr Flow, or Superwhisper) receives that audio and handles it under its own privacy terms, which may include sending it to its own transcription service. Open Pocket then switches the input back, to the microphone you used before or the one you choose in Settings. You can turn the switching off. If you choose Hex, Open Pocket instead asks the running Hex, through Hex's local interface on your Mac (127.0.0.1), to record that dictation from Pocket Mic, using the address and access token Hex keeps in its own folder; your Mac's input doesn't change.
- **Recordings:** in the TestFlight build, if you turned on iCloud sync in Open Pocket on iPhone, the Mac shows that library from the Open Pocket folder in the same Apple Account's iCloud Drive, read only: folder names, recording details (date, length, size, checksum), transcripts, AI titles and summaries, and notes, plus a recording's audio when you play it. iCloud Drive downloads those files to your Mac. The Mac app does not change, move, delete, or copy out anything in that folder. Nothing is read until you open Recordings. If you choose Transcribe with Hex for a recording, Open Pocket sends its audio to the running Hex on your Mac, which transcribes it offline; the transcript is kept in Open Pocket's storage on your Mac and isn't added to iCloud.
- **Recent dictations:** if you use OpenWhispr or Hex, Open Pocket reads its history on your Mac, read only, to show the text of recent dictations. That text stays on your Mac. Copy last dictation in the menu-bar menu puts the newest text on the clipboard only when you choose it.
- **Gestures:** while gestures are on, Open Pocket starts a recording on the recorder so its audio streams to the Mac. The recorder keeps that recording like any other. To run actions you set for a particular app, Open Pocket checks which app is in front when it detects a gesture. This check stays on your Mac.
- **Notifications and screen lock:** if you allow notifications, Open Pocket shows local notifications when the recorder's battery is low. With Release when this Mac locks on, it watches for the screen locking and the Mac sleeping, only to release the recorder's Bluetooth connection and reconnect afterwards.
- **Tap training:** the calibration analyzes audio on your Mac. You can choose to keep a session (its audio and prompt timings) in the app's storage on your Mac.
- **Accessibility:** Open Pocket uses this macOS permission only to press the keyboard shortcuts and media keys you configure. It does not read what is on your screen.
- Settings, gesture actions, dictation timings, and the tap model are stored on your Mac.

## Diagnostics, beta feedback, and support

The iPhone app keeps diagnostic information for troubleshooting and can export a report when you request it. It attempts to redact credentials and identifiers; review a report before sharing it. No advertising SDK or cross-app advertising tracking is implemented in this beta.

Apple operates TestFlight and may collect beta usage, crash information, and feedback under its terms and privacy policy, and make relevant reports available to the developer. If you send feedback or email support, the developer receives the contact details and content you include and uses them to respond and investigate the issue. Avoid including private recordings or credentials in those messages.

## Controls and retention

Local recordings and saved text remain in app storage until removed with the app's data. Forgetting a recorder connection or removing a provider key does not delete saved recordings. ChatGPT sign-out removes session tokens but retains saved account registration information for reconnection; iOS Keychain items may survive app deletion, so use the app's credential controls before deleting it when possible.

On the Mac, removing the app removes its settings and saved calibration sessions. Remove the Pocket key in Keychain Access if it remains, and Pocket Mic by deleting it from `/Library/Audio/Plug-Ins/HAL`. A copy of the key in iCloud Keychain isn't removed with the app.

Disabling iCloud sync retains existing local and cloud copies. Delete cloud files separately in Files/Finder if desired; while sync is enabled, remaining local copies can be published again. The app does not propagate cloud deletions to local copies. Uninstalling the app does not remove copies in iCloud, recipient apps, or provider systems.

Cancelling a request or removing a key cannot guarantee remote cancellation, avoid charges already incurred, revoke the provider's credential, or delete provider-held content. Manage those controls directly with the relevant provider.

You can ask about, access, correct, or request deletion of personal information you have sent to the developer by emailing **hi@arminayat.com**. Requests about provider-held or iCloud information should also be directed to the corresponding service. Applicable legal retention obligations may limit deletion of support records.

## This page

This notice and the beta information page are hosted on GitHub Gist. GitHub handles visits to those pages under its [privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement). App data handling changes will be reflected in an updated notice.
