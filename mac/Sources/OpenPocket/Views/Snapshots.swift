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
        for scheme in [ColorScheme.light, .dark] { renderIllustrations(scheme: scheme, to: dir) }
        NSApp.appearance = NSAppearance(named: .aqua)
        model.ble.applyPreview(name: "PKT01_BLUE_2617502a", battery: 72, firmware: "1.8", mode: .normal)
        renderSetup(model: model, to: dir)
        let shots: [(String, Pane, Bool, Bool)] = [
            ("1-dictate", .dictate, false, true),
            ("2-listening", .dictate, true, true),
            ("4-settings", .settings, false, true),
            ("5-recordings", .recordings, false, true),
            ("6-gestures", .gestures, false, true),
            ("7-gesture-actions", .gestureActions, false, true),
            ("8-calibration-taps", .gestureCalibration, false, true),
            ("9-calibration-results", .gestureCalibration, true, true),
            ("10-recordings-signed-out", .recordings, true, true),
        ]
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
            if pane == .recordings {
                model.recordings.applyPreview(status: listening ? .signedOut : .ready,
                                              snapshot: listening ? LibrarySnapshot() : sampleLibrary)
            }
            if pane == .gestureCalibration {
                model.gestures.calibration.applyPreview(results: listening)
                model.dictation.applyPreview(listening: false)
            } else {
                model.dictation.applyPreview(listening: listening && pane != .recordings)
            }
            let height: CGFloat = pane == .settings ? 1720 : pane == .gestureActions ? 1180 : pane == .gestures ? 940 : 860
            write(ShellView().environmentObject(model), width: 1280, height: height, name: name, to: dir)
        }
    }

    /// The setup wizard, one shot per step, plus the account step at the window's smallest size.
    @MainActor private static func renderSetup(model: AppModel, to dir: URL) {
        model.dictation.applyPreview(listening: false)
        let steps: [(String, SetupStep, String?, Bool, CGSize)] = [
            ("3a-setup-welcome", .welcome, nil, false, CGSize(width: 1180, height: 780)),
            ("3b-setup-account", .account, nil, false, CGSize(width: 1180, height: 780)),
            ("3c-setup-account-saved", .account, "RRABCDEFGHIJKLFE", false, CGSize(width: 1180, height: 780)),
            ("3d-setup-connect", .connect, "RRABCDEFGHIJKLFE", false, CGSize(width: 1180, height: 780)),
            ("3e-setup-pocket-mic", .mic, "RRABCDEFGHIJKLFE", false, CGSize(width: 1180, height: 780)),
            ("3f-setup-accessibility", .accessibility, "RRABCDEFGHIJKLFE", false, CGSize(width: 1180, height: 780)),
            ("3g-setup-app", .app, "RRABCDEFGHIJKLFE", true, CGSize(width: 1180, height: 780)),
            ("3h-setup-done", .done, "RRABCDEFGHIJKLFE", true, CGSize(width: 1180, height: 780)),
            ("3i-setup-account-small", .account, nil, false, CGSize(width: 900, height: 620)),
        ]
        for (name, step, key, allowed, size) in steps {
            model.applyPreview(key: key, accessibility: allowed, micInstalled: step != .mic && step != .accessibility && key != nil,
                               accountLabel: key == nil ? nil : "owner@example.test")
            model.setupStep = step
            model.pane = .setup
            write(OnboardingView().environmentObject(model), width: size.width, height: size.height, name: name, to: dir)
        }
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

    /// Three made-up recordings over two days: AI title, folder title, and neither.
    private static var sampleLibrary: LibrarySnapshot {
        func manifest(_ date: String, _ time: String, _ minutes: Double, _ n: Int) -> RecordingArchive.Manifest {
            let ts = date.replacingOccurrences(of: "-", with: "") + time
            return .init(id: "\(date)/\(ts)", date: date, timestamp: ts, durationSeconds: minutes * 60 + 7,
                         bytes: Int(minutes * 480_000), sha256: String(repeating: "\(n)", count: 64))
        }
        let at = "2026-11-21T15:02:11.000Z"
        return LibrarySnapshot(recordings: [
            LibraryRecording(
                manifest: manifest("2026-11-21", "140500", 23, 1),
                summary: .init(kind: .summary, text: "Agreed to ship the Mac beta with Recordings read from iCloud. The list groups recordings by day; the detail shows the summary, transcript and notes, with audio that downloads when you press play.", updatedAt: at, title: "Mac beta review", provider: "openai", model: "gpt-5-mini"),
                transcript: .init(kind: .transcript, text: "Okay, let's go through the Mac beta. Recordings now come straight from the iPhone's iCloud folder, so there's nothing to set up on the Mac besides signing in to iCloud with the same account…", updatedAt: at, provider: "openai", model: "whisper-1"),
                note: .init(kind: .note, text: "Follow up: TestFlight notes for the next build.", updatedAt: at, revision: "8a6f0c2e-3b1d-4c5e-9f7a-2d4b6c8e0f1a"),
                audioPath: "2026-11-21/14.05 – Mac beta review/audio.mp3"),
            LibraryRecording(manifest: manifest("2026-11-21", "093000", 4, 2), folderTitle: "Standup",
                             audioPath: "2026-11-21/09.30 – Standup/audio.mp3"),
            LibraryRecording(manifest: manifest("2026-11-20", "181200", 1, 3), audioPath: "2026-11-20/18.12/audio.mp3"),
        ], pending: 2)
    }
}
