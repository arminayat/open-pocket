# Pocket recorder service

Keeps the iPhone and the recorder together while Open Pocket isn't open: it fetches new recordings, deletes those deleted in the app, starts and stops recordings for controls, Siri and Shortcuts, and asks "Still recording?". All of it is Swift, because iOS starts the app in the background without running any JavaScript.

## Who holds the recorder

The recorder talks to one app at a time, and inside the app to one owner:

- **App open:** `src/contexts/pocket-context.tsx` holds the link through react-native-ble-plx.
- **App closed or in the background:** `RecorderService` holds it through its own `CBCentralManager`, which iOS restores.

`pause()` and `resume()` in `index.ts` pass it on. `src/contexts/recorder-service.ts` calls them, tells the service what it may do (`configure`), and takes over what arrived (`arrivals`, `adopted`). With **Share Pocket with my Mac** on, the service lets go after every look and comes back about every 15 minutes, unless another app on the iPhone [has the recorder too](#rules-worth-keeping). With **Get new recordings** off, it lets go too, unless a recording runs or a control needs the recorder.

Passing it on must not break anything off. When the app opens, the service finishes the question it is asking or the recording it is fetching, and the app joins the open link instead of making a new one. A control that is used while the app is open hands its command to the app, which checks whether anyone still waits for it.

When a person swipes the app away in the app switcher, iOS doesn't start it again until they open it.

## Files

| File | What it does |
| --- | --- |
| `ios/Shared/PocketWire.swift`, `PocketSession.swift` | The recorder's protocol: sign in, list, download, delete, start and stop. No CoreBluetooth. The Mac app uses the same two files through a symlink. |
| `ios/RecorderService.swift` | What to do when, and in which order. |
| `ios/RecorderStore.swift` | Settings and arrived recordings, in Application Support. |
| `ios/BluetoothLink.swift` | The connection, including restoring it. |
| `ios/RecorderCenter.swift` | Joins the service with iOS and the app: background time, Keychain copy of the key, reminder, Live Activity, Shortcuts. |
| `ios/RecordingReminder.swift`, `RecordingActivity*.swift`, `ShortcutsDesk.swift` | The notification, the Live Activity, and files for "Get Recording" and "Save Transcript". |
| `controls/` | The control "Record with Pocket", the Live Activity's looks and the App Intents. `plugins/with-controls.js` compiles them into the app and into the extension `OpenPocketControls` on every prebuild, because App Intents have to be part of the app itself. |

A copy of the recorder's key is kept in the Keychain, on this iPhone only and readable after the first unlock, since the app's own item can't be read while the iPhone is locked.

## Rules worth keeping

- **Never send "start" twice.** A second `APP&STA` stops the recording. Starting while something records only shows that recording.
- A recording counts as fetched only when size, end signal and repeated Bluetooth packets add up. A half one is deleted.
- Never delete on the recorder without a record of the deletion made in the app. While the app is closed, each deletion is tried once, so a recorder that refuses doesn't keep new recordings waiting.
- **Spare the batteries.** Out of reach costs nothing: iOS connects as soon as the recorder is back. After four connections in a row that failed or ended within five minutes, the service waits five minutes before the next one. A key the recorder refused is tried again only when there is another one.
- **Never wait without a connection or a request for one.** iOS pauses the app within seconds, timers included, and only Bluetooth brings it back. So a pause is always a connection that iOS should make later (`CBConnectPeripheralOptionStartDelayKey`, whole seconds only). iOS ignores the delay while anything on the iPhone has the recorder: the app's own connection takes a moment to end, and iOS may keep the link a little longer than its last user. So the service hangs up, stays awake for one second, then two, then four, and asks again each time.
- **Another app on the iPhone can keep the recorder from the Mac.** While the vendor's app has it, the service waits on the connection it got, where it also hears when a recording ends. iOS doesn't say when the other app lets go. The Mac then gets the recorder only after the next recording, after it was out of reach, or after Open Pocket was opened and left again. No recording is lost.
- A recording under four seconds was pressed by accident and stays on the recorder.
- Reminder times are in hours; use whole hours, because the texts say so.

## Checks

`npm run test:recorder-native` plays a made-up recorder (`tests/FakePocket.swift`) against the protocol and the service. The Mac's checks use the same stand-in. Bluetooth itself, restoring the app and a real recorder can only be checked on an iPhone. In the simulator the control, the Live Activity and the notifications work, but there is no Bluetooth.

To try "Still recording?", send it with `xcrun simctl push` and the category `openpocket.recording`. Then tap it and both of its buttons, with the app open, left and closed. Afterwards the app must still be running and there must be no new crash report: iOS can end an app after it has done everything right.
