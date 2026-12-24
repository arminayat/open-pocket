import AppKit
import SwiftUI

/// `OpenPocket --snapshot <dir>`: renders each screen offscreen to PNG with sample
/// device state, for comparing against the design without screen-recording access.
enum Snapshots {
    @MainActor static func render(model: AppModel, to dir: URL) {
        // The sample rules and hotkey go through stores that save to UserDefaults: put the real settings back after.
        let domain = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName
        let saved = UserDefaults.standard.persistentDomain(forName: domain)
        defer {
            if let saved { UserDefaults.standard.setPersistentDomain(saved, forName: domain) }
            else { UserDefaults.standard.removePersistentDomain(forName: domain) }
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        model.dictation.hooks.isTrusted = { model.accessibility }
        for scheme in [ColorScheme.light, .dark] { renderIllustrations(scheme: scheme, to: dir) }
        NSApp.appearance = NSAppearance(named: .aqua)
        model.ble.applyPreview(name: "PKT01_BLUE_2617502a", battery: 72, firmware: "1.8", mode: .normal)
        renderSetup(model: model, to: dir)
        renderDictation(model: model, to: dir)
        let shots: [(String, Pane, Bool, Bool)] = [
            ("1-dictate", .dictate, false, true),
            ("2-listening", .dictate, true, true),
            ("4-settings", .settings, false, true),
            ("6-gestures", .gestures, false, true),
            ("7-gesture-actions", .gestureActions, false, true),
            ("8-calibration-taps", .gestureCalibration, false, true),
            ("9-calibration-results", .gestureCalibration, true, true),
        ]
        renderRecordings(model: model, to: dir)
        model.recordings.assistants.applyPreview(isOn: true, uses: [.claude: .init(seen: Date(), read: Date())])
        model.gestures.applyPreview()
        model.rules.rules = [
            GestureRule(gesture: .tap1, location: nil, minConfidence: 0.6, action: .keys(.openWhispr)),
            GestureRule(gesture: .tap2, location: .top, minConfidence: 0.7, action: .media(.playPause)),
            GestureRule(gesture: .tap3, location: nil, minConfidence: 0.6, action: .runShortcut(name: "Focus")),
            GestureRule(gesture: .swipe, location: nil, minConfidence: 0.6, action: .keys(nil), enabled: false),
        ]
        for (name, pane, listening, setupDone) in shots {
            model.applyPreview(key: "RRABCDEFGHIJKLFE", accessibility: setupDone, micInstalled: true,
                               accountLabel: "owner@example.test")
            model.pane = pane
            if pane == .gestureCalibration {
                model.gestures.calibration.applyPreview(results: listening)
                model.dictation.applyPreview(listening: false)
            } else {
                model.dictation.applyPreview(listening: listening)
            }
            let height: CGFloat = pane == .settings ? 2620 : pane == .gestureActions ? 1180 : pane == .gestures ? 940 : pane == .dictate && !listening ? 1000 : 860
            write(ShellView().environmentObject(model), width: 1280, height: height, name: name, to: dir)
        }
    }

    /// The Recordings page: a finished meeting, a search, new recordings on their way, and a Mac without iCloud.
    @MainActor private static func renderRecordings(model: AppModel, to dir: URL) {
        let recordings = model.recordings, sample = sampleLibrary, meeting = sample.recordings[0], new = sample.recordings[1]
        model.applyPreview(key: "RRABCDEFGHIJKLFE", accessibility: true, micInstalled: true, accountLabel: "owner@example.test")
        model.dictation.applyPreview(listening: false)
        model.pane = .recordings
        func shoot(_ name: String) { write(ShellView().environmentObject(model), width: 1280, height: 980, name: name, to: dir) }

        recordings.store.applyPreview(status: .ready, snapshot: sample)
        recordings.store.player.applyPreview(duration: meeting.manifest.durationSeconds, position: 21, playing: true)
        recordings.page.applyPreview(current: 3)
        recordings.reminders.applyPreview([meeting.manifest.id: ["Check the prices"]])
        shoot("5a-recordings")

        recordings.search.applyPreview(query: "boxes", in: sample.recordings)
        shoot("5b-recordings-search")

        recordings.search.applyPreview(query: "", in: [])
        let coming = ["20261121140500", "20261121170200"].map { RecorderFile(date: "2026-11-21", stamp: $0, seconds: 700) }
        recordings.downloads.applyPreview(receiving: .init(file: coming[0], began: Date() - 20, received: 1_100_000, expected: 2_800_000), waiting: coming)
        recordings.store.applyPreview(status: .ready, snapshot: sample, selection: new.id)
        recordings.page.applyPreview(current: nil)
        recordings.hex.applyPreview(jobs: [new.id: .transcribing(0.4)], left: 2)
        shoot("5c-recordings-new")

        recordings.downloads.applyPreview()
        recordings.hex.applyPreview(jobs: [:], left: 0)
        recordings.store.applyPreview(status: .signedOut)
        shoot("5d-recordings-signed-out")
        recordings.store.applyPreview(status: .ready, snapshot: sample)
    }

    /// The setup wizard, one shot per step, plus the account step at the window's smallest size.
    @MainActor private static func renderSetup(model: AppModel, to dir: URL) {
        model.dictation.applyPreview(listening: false)
        let size = CGSize(width: 1180, height: 780), key = "RRABCDEFGHIJKLFE"
        let steps: [(name: String, step: SetupStep, key: String?, app: DictationApp, hasMic: Bool, isAllowed: Bool, size: CGSize)] = [
            ("3a-setup-welcome", .welcome, nil, .none, false, false, size),
            ("3b-setup-account", .account, nil, .none, false, false, size),
            ("3c-setup-account-saved", .account, key, .none, false, false, size),
            ("3d-setup-connect", .connect, key, .none, false, false, size),
            ("3e-setup-pocket-mic", .mic, key, .none, false, false, size),
            ("3f-setup-app", .app, key, .none, true, false, size),
            ("3g-setup-app-chosen", .app, key, .find("wisprflow"), true, false, size),
            ("3h-setup-accessibility", .accessibility, key, .find("openwhispr"), true, false, size),
            ("3i-setup-almost-done", .done, key, .find("openwhispr"), true, false, size),
            ("3j-setup-done", .done, key, .find("openwhispr"), true, true, size),
            ("3k-setup-account-small", .account, nil, .none, false, false, CGSize(width: 900, height: 620)),
        ]
        // Without a key nothing is connected yet.
        func usePocket(hasKey: Bool) {
            model.ble.applyPreview(name: "PKT01_BLUE_2617502a", battery: 72, firmware: "1.8", mode: .normal, status: hasKey ? .connected : .noKey)
        }
        for shot in steps {
            usePocket(hasKey: shot.key != nil)
            model.settings.choose(app: shot.app)
            model.applyPreview(key: shot.key, accessibility: shot.isAllowed, micInstalled: shot.hasMic,
                               accountLabel: shot.key == nil ? nil : "owner@example.test")
            model.setupStep = shot.step
            model.pane = .setup
            write(OnboardingView().environmentObject(model), width: shot.size.width, height: shot.size.height, name: shot.name, to: dir)
        }
        usePocket(hasKey: true)
        model.settings.recordingsOnly = true
        model.applyPreview(key: key, accessibility: false, micInstalled: false)
        model.setupStep = .done
        write(OnboardingView().environmentObject(model), width: size.width, height: size.height, name: "3l-setup-recordings-only", to: dir)
        model.settings.recordingsOnly = false
    }

    /// The Dictate page before dictation is set up, while something is in its way, and paused.
    @MainActor private static func renderDictation(model: AppModel, to dir: URL) {
        model.pane = .dictate
        model.dictation.applyPreview(listening: false)
        func shoot(_ name: String, height: CGFloat = 860) { write(ShellView().environmentObject(model), width: 1280, height: height, name: name, to: dir) }
        model.settings.choose(app: .none)
        model.applyPreview(key: "RRABCDEFGHIJKLFE", accessibility: false, micInstalled: false)
        shoot("1b-dictate-not-set-up")
        model.settings.choose(app: .hex)
        model.applyPreview(key: "RRABCDEFGHIJKLFE", accessibility: false, micInstalled: true)
        model.dictation.applyPreview(listening: false, hexState: .needsMicLab)
        shoot("1c-dictate-in-the-way", height: 1100)
        // Everything the button can do, into one app, while Return isn't allowed yet.
        model.settings.dictatesInto = MacApp(bundleID: "com.apple.Notes", name: "Notes")
        (model.settings.pressAgainSends, model.settings.savesThoughts, model.settings.remindsOfThoughts) = (true, true, true)
        let unheard = KeptDictation(began: Date() - 90, seconds: 42, sound: Data([0]), title: "Hex didn’t hear your Pocket", why: "Update Hex, or quit it and open it again.")
        model.dictation.applyPreview(listening: false, kept: unheard)
        shoot("1d-dictate-kept", height: 1240)
        model.applyPreview(key: "RRABCDEFGHIJKLFE", accessibility: true, micInstalled: true)
        model.dictation.applyPreview(listening: true, hexState: .ready)
        shoot("2b-listening-into-an-app")
        model.settings.dictatesInto = nil
        model.dictation.applyPreview(listening: false, hexState: .ready)
        shoot("1g-dictate-hex", height: 1100)
        (model.settings.pressAgainSends, model.settings.savesThoughts, model.settings.remindsOfThoughts) = (false, false, false)

        model.settings.choose(app: .find("openwhispr"))
        model.dictation.applyPreview(listening: false)
        model.settings.hexHintDismissed = false
        shoot("1e-dictate-hex-hint", height: 1140)
        model.settings.hexHintDismissed = true
        model.settings.paused = true
        shoot("1f-dictate-paused", height: 1040)
        model.settings.paused = false
    }

    @MainActor private static func write(_ content: some View, width: CGFloat, height: CGFloat, name: String, to dir: URL) {
        let view = content
            .frame(width: width, height: height)
            .environment(\.colorScheme, .light)
            .environment(\.isSnapshot, true)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: dir.appendingPathComponent("\(name).png"))
        print("wrote \(name).png")
    }

    /// Every illustration in both states, to check paint order, framing and stroke widths.
    @MainActor private static func renderIllustrations(scheme: ColorScheme, to dir: URL) {
        let scenes: [(String, IsoScene)] = [
            ("welcome", Illustration.welcome()),
            ("account, no key", Illustration.account(saved: false)),
            ("account, key saved", Illustration.account(saved: true)),
            ("connect, looking", Illustration.connect(connected: false, value: "Looking for your Pocket")),
            ("connect, connected", Illustration.connect(connected: true, value: "PKT01 · 72%")),
            ("Pocket Mic, missing", Illustration.pocketMic(installed: false)),
            ("Pocket Mic, installed", Illustration.pocketMic(installed: true)),
            ("hotkey, not allowed", Illustration.hotkey(.openWhispr, allowed: false)),
            ("hotkey, allowed", Illustration.hotkey(.openWhispr, allowed: true)),
            ("dictation app", Illustration.dictationApp(appName: "OpenWhispr", detail: Shortcut.openWhispr.display, ready: true)),
            ("ready", Illustration.ready()),
            ("signal path, idle", Illustration.signalPath(connected: true, micReady: true, listening: false)),
            ("signal path, listening", Illustration.signalPath(connected: true, micReady: true, listening: true)),
            ("signal path, offline", Illustration.signalPath(connected: false, micReady: false, listening: false)),
        ]
        let columns = 3
        let sheet = VStack(alignment: .leading, spacing: 18) {
            ForEach(0..<((scenes.count + columns - 1) / columns), id: \.self) { row in
                HStack(alignment: .top, spacing: 18) {
                    ForEach(row * columns..<min(scenes.count, row * columns + columns), id: \.self) { i in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(scenes[i].0).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.muted)
                            IllustrationPanel(scene: scenes[i].1, height: 300).frame(width: 400)
                        }
                    }
                }
            }
        }
        .padding(24)
        .background(Palette.background)
        .environment(\.colorScheme, scheme)
        NSApp.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        let name = "0-illustrations-\(scheme == .dark ? "dark" : "light").png"
        try? png.write(to: dir.appendingPathComponent(name))
        print("wrote \(name)")
    }

    /// A made-up library: a finished meeting, a new recording, a short idea, and one from the day before.
    private static var sampleLibrary: LibrarySnapshot {
        let at = "2026-11-21T15:02:11.000Z"
        func recording(_ stamp: String, _ seconds: Double, _ n: Int, said: TranscriptText? = nil) -> LibraryRecording {
            let date = "\(stamp.prefix(4))-\(stamp.dropFirst(4).prefix(2))-\(stamp.dropFirst(6).prefix(2))"
            var r = LibraryRecording(manifest: .init(id: "\(date)/\(stamp)", date: date, timestamp: stamp, durationSeconds: seconds,
                                                     bytes: Int(seconds * 4000), sha256: String(repeating: "\(n)", count: 64)))
            r.audioPath = "\(date)/\(stamp)/audio.mp3"
            r.transcript = said.map { .init(kind: .lines, text: $0.text, updatedAt: at, provider: "hex", model: "parakeet", marks: $0.marks, speakers: $0.speakers) }
            return r
        }
        let talk: [(Double, Int, String)] = [
            (0, 0, "So the main thing we need to decide today is the launch date. I think January works, if the packaging is ready."),
            (8, 1, "January is fine for me. The packaging arrives on the tenth, and I still need two days for the photos."),
            (15, 0, "Good. Then let’s say the twentieth. Can you send the photos to Mia by Friday?"),
            (21, 1, "Yes, I’ll do that. One more thing: the website text isn’t final yet, and we should check the prices again."),
            (31, 0, "Agreed. I’ll check the prices tomorrow morning and write the text this week."),
            (36, 1, "Perfect. How about the reusable boxes? The smaller size is a lot cheaper."),
            (45, 0, "Let’s take the smaller one for the first batch. We can always add the larger one later."),
        ]
        let lines = talk.enumerated().map { index, line in
            TranscriptLine(text: line.2, start: line.0, end: talk.indices.contains(index + 1) ? talk[index + 1].0 : 52, speaker: line.1)
        }
        var meeting = recording("20261121130500", 1387, 1, said: TranscriptText(lines: lines, speakers: ["Anna", ""]))
        meeting.summary = .init(kind: .summary, text: """
            The launch moves to **20 January**, because the packaging arrives on the tenth and the photos need two more days.

            ## Decisions
            - Launch on 20 January
            - Order the smaller reusable box first

            To-dos:
            - Send the photos to Mia [2026-11-27]
            - Check the prices [2026-11-22]
            - Write the website text
            """, updatedAt: at, title: "Launch date and packaging", provider: "anthropic", model: "claude-sonnet-5-6")
        meeting.note = .init(kind: .note, text: "Ask the printer about recycled paper.", updatedAt: at, revision: "8a6f0c2e-3b1d-4c5e-9f7a-2d4b6c8e0f1a")
        var older = recording("20261120171200", 247, 4)
        older.folderTitle = "Standup"
        return LibrarySnapshot(recordings: [
            meeting, recording("20261121101500", 612, 2),
            recording("20261121083000", 41, 3, said: TranscriptText(text: "Idea for the shop: sell the boxes in sets of three, with a small discount.")), older,
        ])
    }
}
