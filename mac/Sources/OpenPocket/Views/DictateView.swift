import SwiftUI

struct DictateView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var recentBox = Box<[DictationEntry]>([])

    private var listening: Bool { model.dictation.phase != .idle }
    private var appName: String { model.settings.app.called }

    var body: some View {
        Page {
            PageHeader(
                title: listening ? "Listening" : "Dictate",
                subtitle: listening
                    ? "\(appName.startingSentence) is recording from Pocket Mic. Your usual mic comes back when you finish."
                    : !model.usesDictation ? "Your Pocket as this Mac’s microphone."
                    : "Press your Pocket’s button, talk, press again. \(appName.startingSentence) types it where your cursor is.")

            if model.usesDictation, !model.settings.paused, !listening, let (what, _) = model.dictation.blocker() {
                Notice(text: "\(what), so your Pocket’s button makes recordings for now.") {
                    if model.settings.app.viaHex, model.dictation.hexState == .notRunning {
                        Button("Open Hex") { HexApp.open() }.buttonStyle(SecondaryButtonStyle(compact: true))
                    } else {
                        Button("Finish setup") { model.setUpDictation() }.buttonStyle(SecondaryButtonStyle(compact: true))
                    }
                }
            } else if let notice = model.dictation.notice { Notice(text: notice) }

            if listening {
                livePanel
                liveCards
            } else if !model.usesDictation {
                panel(title: "Let your Pocket type for you",
                      text: "Press its button and talk, and the words appear where your cursor is. This takes a virtual microphone and a dictation app, such as Hex, which is free. Until then, the button makes recordings.") {
                    Button("Set up dictation") { model.setUpDictation() }.buttonStyle(PrimaryButtonStyle()).padding(.top, 8)
                }
                if !recentBox.value.isEmpty { recentSection }
            } else {
                HStack(alignment: .top, spacing: 16) {
                    recorderCard.frame(minWidth: 340, maxHeight: .infinity, alignment: .top)
                    appCard.frame(minWidth: 280, maxHeight: .infinity, alignment: .top)
                }
                .fixedSize(horizontal: false, vertical: true)
                pressPanel
                recentSection
            }
        }
        .onAppear(perform: reload)
        .onChange(of: model.dictation.phase) { _, phase in
            if phase == .idle { DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: reload) }
        }
    }

    private func reload() {
        recentBox.value = History.recent(source: model.settings.app.history)
    }

    // MARK: Ready

    private var recorderCard: some View {
        Card {
            HStack(alignment: .top, spacing: 16) {
                PocketDeviceView(finish: Finish(deviceName: model.ble.name), connected: model.ble.status == .connected)
                    .frame(width: 84)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Chip(text: model.ble.status.label, tone: model.ble.status == .connected ? .green : .grey)
                        Spacer()
                        MoreMenu(label: "Recorder actions") {
                            if model.ble.released {
                                Button("Connect") { model.ble.resume() }
                            } else {
                                Button("Reconnect") { model.ble.reconnect(with: model.key) }
                                Button("Release for iPhone") { model.ble.release() }
                            }
                            Button("Settings") { model.pane = .settings }
                        }
                    }
                    Text(shortName).font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text(model.ble.mode == .call ? "Switch: Call (contact mic)" : "Switch: Normal (voice)")
                        .font(.system(size: 13)).foregroundStyle(model.ble.mode == .call ? Palette.warn : Palette.body)
                    Spacer(minLength: 0)
                    Text(deviceLine).font(.system(size: 13)).foregroundStyle(model.batteryLow ? Palette.warn : Palette.muted)
                }
                .frame(minHeight: 131, maxHeight: .infinity)
            }
        }
    }

    private var appCard: some View {
        Card(padding: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("DICTATION APP").font(.system(size: 12, weight: .semibold)).tracking(0.6).foregroundStyle(Palette.muted)
                Text(model.settings.app.name).font(Typeface.serif(28)).foregroundStyle(Palette.ink)
                Text(model.settings.app.viaHex ? "Open Pocket asks it directly, no hotkey"
                                                : "\(model.settings.shortcut?.display ?? "No hotkey") · \(model.settings.style.label.lowercased())")
                    .font(.system(size: 13)).foregroundStyle(Palette.body)
                Text(micLine).font(.system(size: 13)).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Change") { model.pane = .settings }
                    .buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.link)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private var pressPanel: some View {
        if model.settings.paused {
            panel(title: "Dictation is paused", text: "Until you go on, your Pocket’s button makes recordings.") {
                Button("Resume dictation") { model.settings.paused = false }.buttonStyle(SecondaryButtonStyle(compact: true)).padding(.top, 8)
            }
        } else {
            panel(title: "Press the side button to start",
                  text: "Hold the Pocket a few centimetres from your mouth and start talking right after the press.") {
                Text("To record a meeting or a thought instead, click Record under [Recordings](openpocket://recordings).")
                    .font(.system(size: 13)).foregroundStyle(Palette.muted).tint(Palette.link).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                    .environment(\.openURL, OpenURLAction { _ in model.pane = .recordings; return .handled })
            }
        }
    }

    /// What to do next, beside a drawing of the way the voice takes.
    private func panel<Action: View>(title: String, text: String, @ViewBuilder action: () -> Action) -> some View {
        HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(Typeface.serif(28)).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
                Text(text).font(.system(size: 14)).foregroundStyle(Palette.body).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                action()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            IsoDrawing(scene: Illustration.signalPath(connected: model.ble.status == .connected,
                                                      micReady: model.micInstalled, listening: false), pad: 8)
                .frame(width: 430, height: 220)
        }
        .padding(.leading, 28).padding(.trailing, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(Palette.illustrationBg))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.border))
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Recent dictations")
            if recentBox.value.isEmpty {
                Card { Text("Nothing yet. Your Pocket dictations show up here.").font(.system(size: 14)).foregroundStyle(Palette.muted) }
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(recentBox.value.enumerated()), id: \.element.id) { i, entry in
                        HStack(alignment: .firstTextBaseline, spacing: 16) {
                            Text(entry.text ?? "Dictation").font(.system(size: 14))
                                .foregroundStyle(entry.text == nil ? Palette.muted : Palette.ink)
                                .lineLimit(2)
                            Spacer()
                            Text("\(entry.date.formatted(date: .omitted, time: .shortened)) · \(String(format: "%.1f s", entry.seconds))")
                                .font(.system(size: 13)).foregroundStyle(Palette.muted).monospacedDigit()
                        }
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        if i < recentBox.value.count - 1 { Rectangle().fill(Palette.divider).frame(height: 1) }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 14).fill(Palette.background))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.border))
                Text(model.settings.appID == "openwhispr" || model.settings.app.viaHex
                     ? "From \(model.settings.app.name)’s history. Other dictation apps show time and length only."
                     : "Time and length only. Text comes from OpenWhispr’s or Hex’s history when you use one of them.")
                    .font(.system(size: 12)).foregroundStyle(Palette.muted).padding(.horizontal, 4)
            }
        }
    }

    // MARK: Listening

    private var livePanel: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 32) {
                HStack(spacing: 14) {
                    Circle().fill(Palette.orange).frame(width: 14, height: 14)
                        .background(Circle().fill(Palette.orangeRing).frame(width: 26, height: 26))
                    TimelineView(.periodic(from: .now, by: 0.5)) { context in
                        Text(elapsed(at: context.date)).font(Typeface.serif(56)).monospacedDigit().foregroundStyle(Palette.ink)
                    }
                }
                LevelBars(levels: Array(model.dictation.levels.suffix(30)))
            }
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.dictation.phase == .finishing ? "Sending to \(appName)…" : "Press the side button again to finish")
                        .font(Typeface.serif(26)).foregroundStyle(Palette.ink)
                    if let target = model.dictation.targetApp {
                        (Text("Text goes into ") + Text(target).fontWeight(.semibold) + Text(", the app in front."))
                            .font(.system(size: 14)).foregroundStyle(Palette.body)
                    }
                }
                Spacer()
                Button("Finish now") { model.dictation.finishNow() }
                    .buttonStyle(PrimaryButtonStyle(color: Palette.orange, foreground: .white))
                    .disabled(model.dictation.phase == .finishing)
            }
        }
        .padding(.horizontal, 32).padding(.vertical, 28)
        .background(RoundedRectangle(cornerRadius: 18).fill(Palette.listeningBg))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Palette.listeningBorder))
    }

    private var liveCards: some View {
        HStack(spacing: 12) {
            statusCard("Pocket", "Streaming", "Voice mic\(model.ble.battery.map { " · \($0)%" } ?? "")", accent: true)
            statusCard("Mac input", AudioDevices.pocketMicName,
                       model.settings.switchInput && !model.settings.app.viaHex ? "Back to \(InputSwitch.returnName(choice: model.settings.returnInputUID)) after"
                                                  : "\(appName.startingSentence) listens to it", accent: false)
            statusCard("Dictation app", model.settings.app.name, model.settings.app.viaHex ? "Listening" : "Started with \(model.settings.shortcut?.display ?? "its hotkey")", accent: true)
        }
    }

    private func statusCard(_ label: String, _ value: String, _ detail: String, accent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased()).font(.system(size: 12, weight: .semibold)).tracking(0.6).foregroundStyle(Palette.muted)
            Text(value).font(.system(size: 15, weight: .semibold)).foregroundStyle(accent ? Palette.orangeText : Palette.ink)
            Text(detail).font(.system(size: 13)).foregroundStyle(Palette.muted).lineLimit(1)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.background))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.border))
    }

    // MARK: Helpers

    private var micLine: String {
        if model.settings.app.viaHex { return "It listens to your Pocket for these dictations. Its own microphone stays as it is." }
        guard model.settings.switchInput else { return "Mic: set \(appName) to Pocket Mic" }
        return "Mic: Pocket Mic while you talk, then \(InputSwitch.returnName(choice: model.settings.returnInputUID))"
    }

    private var shortName: String {
        (model.ble.name ?? "Pocket").replacingOccurrences(of: #"_[0-9a-fA-F]{6,}$"#, with: "", options: .regularExpression)
    }

    private var deviceLine: String {
        [model.ble.battery.map { "\($0)%" }, model.ble.firmware.map { "firmware \($0)" }].compactMap { $0 }.joined(separator: " · ")
    }

    private func elapsed(at date: Date) -> String {
        let s = max(0, Int(date.timeIntervalSince(model.dictation.startedAt ?? date)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
