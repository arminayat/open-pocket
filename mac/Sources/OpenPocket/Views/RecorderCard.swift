import SwiftUI

/// The Pocket above the recordings: how it is, and the one thing to do with it. Below it, the switch for transcripts.
struct RecorderCard: View {
    /// Its changes include the recorder's, the dictation's and the settings'.
    @EnvironmentObject private var app: AppModel
    let model: RecordingsModel
    @ObservedObject var downloads: PocketDownloads
    @ObservedObject var hex: HexQueue
    @ObservedObject var store: RecordingsStore

    var body: some View {
        let status = model.status
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                PocketDeviceView(finish: Finish(deviceName: app.ble.name), connected: status.tone != .away).frame(width: 22).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if let detail = status.detail {
                        Text(detail).fixedSize(horizontal: false, vertical: true)
                    } else if status.tone == .recording, let since = app.ble.recorder.since {
                        TimelineView(.periodic(from: since, by: 1)) { time in Text(RecordingNote.clock(time.date.timeIntervalSince(since))) }
                    }
                    if let progress = status.progress { Bar(fraction: progress).padding(.top, 4) }
                }
                .font(.system(size: 12)).foregroundStyle(Palette.muted).monospacedDigit()
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                button(status.action)
            }
            .padding(12)
            if let offer = status.offer {
                let get = downloads.waiting.count == 1 ? "Get it" : "Get them"
                HStack(spacing: 8) {
                    if offer == .decide {
                        Button(get) { app.settings.autoDownload = true }.buttonStyle(SmallPrimaryButtonStyle())
                        Button("Not now") { app.settings.autoDownload = false }.buttonStyle(SmallButtonStyle())
                    } else { Button(get) { downloads.fetchNow() }.buttonStyle(SmallButtonStyle()) }
                }
                .padding(.leading, 34).padding([.horizontal, .bottom], 12)
            }
            if !store.snapshot.recordings.isEmpty || app.settings.transcribeWithHex {
                Rectangle().fill(Palette.divider).frame(height: 1)
                HexRow(hex: hex, store: store)
            }
        }
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.background))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(status.tone == .recording ? Palette.listeningBorder : Palette.border))
    }

    @ViewBuilder private func button(_ action: RecorderStatus.Action?) -> some View {
        switch action {
        case .record:
            Button { app.ble.startRecording() } label: {
                HStack(spacing: 6) { Circle().fill(Palette.record).frame(width: 9, height: 9); Text("Record") }
            }
            .buttonStyle(SmallButtonStyle()).help("Start a recording on your Pocket")
        case .stop:
            Button { app.ble.stopRecording() } label: {
                HStack(spacing: 6) { RoundedRectangle(cornerRadius: 1.5).fill(.white).frame(width: 9, height: 9); Text("Stop") }
            }
            .buttonStyle(SmallPrimaryButtonStyle(color: Palette.record, foreground: .white))
        case .connect: Button("Connect") { app.ble.resume() }.buttonStyle(SmallButtonStyle())
        case .setUp: Button("Set up") { app.openSetup() }.buttonStyle(SmallPrimaryButtonStyle())
        case .turnOnBluetooth: Button("Open Settings") { SystemSettings.bluetooth.open() }.buttonStyle(SmallButtonStyle())
        case .allowBluetooth: Button("Open Settings") { SystemSettings.bluetoothAccess.open() }.buttonStyle(SmallButtonStyle())
        case nil: EmptyView()
        }
    }
}

/// Transcripts from Hex for every recording: a switch, and what it is doing.
private struct HexRow: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var hex: HexQueue
    @ObservedObject var store: RecordingsStore

    private var state: HexControl.State { app.dictation.hexState }
    private var isOn: Bool { app.settings.transcribeWithHex }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Transcribe with Hex").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                Text(detail).font(.system(size: 12)).foregroundStyle(Palette.muted).monospacedDigit().fixedSize(horizontal: false, vertical: true)
                if let progress { Bar(fraction: progress).padding(.top, 4) }
            }
            Spacer(minLength: 0)
            switch state {
            case .notInstalled: Button("Get Hex") { HexApp.get() }.buttonStyle(SmallButtonStyle())
            case .notRunning where isOn && hex.left > 0: Button("Open Hex") { HexApp.open() }.buttonStyle(SmallButtonStyle())
            default: Switch(isOn: Binding(get: { isOn }, set: { app.settings.transcribeWithHex = $0 }), label: "Transcribe with Hex")
            }
        }
        .padding(12)
    }

    private var progress: Double? {
        if let id = hex.working, case .transcribing(let done)? = hex.jobs[id] { return done }
        return nil
    }

    private var detail: String {
        if state == .notInstalled { return "Hex is a free app that writes down what was said, on this Mac." }
        if let id = hex.working, let recording = store.recording(id) {
            let more = max(0, hex.left - 1)
            let name = recording.givenTitle.map { "“\($0)”" } ?? "\(recording.day.formatted(.dateTime.day().month(.abbreviated))), \(recording.manifest.time)"
            return "Transcribing \(name)" + (more > 0 ? " · \(more) more" : "")
        }
        guard isOn else { return "Every recording gets a transcript, free and on this Mac." }
        if let problem = hex.problem { return problem }
        if hex.left == 0 {
            return store.records.other(\.transcribes).map { "\($0.called.startingSentence) does this too. This Mac takes what it gets from the Pocket itself." }
                ?? "Every recording has its transcript."
        }
        let waiting = count(hex.left, "recording is", "recordings are")
        if state == .notRunning { return "\(waiting) waiting for Hex." }
        if app.dictation.phase != .idle { return "\(waiting) waiting until you finish dictating." }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return "\(waiting) waiting while Low Power Mode is on." }
        return "\(waiting) next."
    }
}

/// Progress as a thin line.
struct Bar: View {
    var fraction: Double
    var body: some View {
        Capsule().fill(Palette.segment).frame(height: 4)
            .overlay(alignment: .leading) {
                GeometryReader { space in
                    Capsule().fill(Palette.orange).frame(width: max(4, space.size.width * min(1, max(0, fraction))))
                }
            }
            .animation(.linear(duration: 0.2), value: fraction)
            .accessibilityElement().accessibilityLabel("Progress").accessibilityValue("\(Int(fraction * 100)) percent")
    }
}

/// Buttons inside a card, where the usual ones would be too big.
struct SmallButtonStyle: ButtonStyle {
    var destructive = false
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize()
            .foregroundStyle(destructive ? Palette.record : Palette.ink)
            .padding(.horizontal, 11).frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 7).fill(Palette.background))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Palette.controlBorder))
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

struct SmallPrimaryButtonStyle: ButtonStyle {
    var color: Color = Palette.ink
    var foreground: Color = Palette.background
    var height: CGFloat = 28
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize()
            .foregroundStyle(foreground)
            .padding(.horizontal, height / 2 - 3).frame(height: height)
            .background(RoundedRectangle(cornerRadius: 7).fill(color))
            .opacity(!isEnabled ? 0.35 : configuration.isPressed ? 0.8 : 1)
            .contentShape(Rectangle())
    }
}
