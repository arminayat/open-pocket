import SwiftUI

/// What was said and not typed, and how to still get it.
struct KeptCard: View {
    @EnvironmentObject private var model: AppModel
    let item: KeptDictation

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.state == .copied ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(item.state == .copied ? Palette.chipGreenText : Palette.warn)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.state == .copied ? "Copied" : item.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
                Text(detail).font(.system(size: 13)).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if item.state == .writing { ProgressView().controlSize(.small) } else {
                if item.state != .copied {
                    Button(item.state == .waiting ? "Copy the text" : "Try again") { model.dictation.copyKept() }
                        .buttonStyle(SecondaryButtonStyle(compact: true))
                }
                Button("Dismiss") { model.dictation.forgetKept() }
                    .buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.link).padding(.horizontal, 6)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(item.state == .copied ? Palette.chipGreenBg : Palette.warnBg))
    }

    private var detail: String {
        switch item.state {
        case .waiting: return "\(item.why) What you said at \(item.began.formatted(date: .omitted, time: .shortened)) (\(item.seconds.inWords)) is kept."
        case .writing: return "Hex is writing it down…"
        case .copied: return "Paste it with ⌘V where it should go."
        case .failed(let why): return "\(why) The recording is on your Pocket too."
        }
    }
}

/// For someone who dictates with a hotkey and has Hex, which needs none.
struct HexHint: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Card {
            HStack(spacing: 14) {
                AppIcon(bundleID: HexApp.bundleID, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Connect Hex directly").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text("Open Pocket then tells Hex itself when to listen. No hotkey, and your Mac’s microphone stays as it is. This turns on “Pick the microphone from the CLI” in Hex’s Labs.")
                        .font(.system(size: 13)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button("Connect") { model.connectHex() }.buttonStyle(SecondaryButtonStyle(compact: true))
                Button("Not now") { model.settings.hexHintDismissed = true }
                    .buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.link)
            }
        }
    }
}

/// What each way to press the Pocket's button does, with the switches for the ones that are optional.
struct ButtonGuide: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var reminders: TodoReminders

    private var settings: SettingsStore { model.settings }

    var body: some View {
        RowGroup(title: "Your Pocket’s button") {
            row([.press, .talk, .press], "Dictate", "Press, talk, press.")
            row([.press, .talk, .press, .press], "Send it, too",
                "Press once more right after, and Open Pocket hits Return for you. Wait two seconds before you press it for anything else.",
                isOn: Binding(get: { settings.pressAgainSends }, set: { settings.pressAgainSends = $0 }))
            if settings.pressAgainSends, !model.accessibility {
                Notice(text: "Open Pocket isn’t allowed to press Return yet.") {
                    Button("Allow…") { Hotkey.openAccessibilitySettings() }.buttonStyle(SecondaryButtonStyle(compact: true))
                }
                .padding(12)
                Rectangle().fill(Palette.divider).frame(height: 1)
            }
            if settings.app.viaHex {
                row([.press, .press, .talk, .press], "Save a thought",
                    "Press twice, talk after the tick, then press. Nothing is typed. You find it with its text under Recordings\(model.recordings.export.isOn ? " and in “\(model.recordings.export.records.name)”" : "").",
                    isOn: Binding(get: { settings.savesThoughts }, set: { settings.savesThoughts = $0 }), hasDivider: settings.savesThoughts)
                if settings.savesThoughts {
                    Row(title: "Add thoughts to Reminders", detail: reminders.problem == .notAllowed ? "Open Pocket isn’t allowed to use Reminders." : "Each one becomes a reminder that leads back to its recording.",
                        showDivider: false) {
                        if reminders.problem == .notAllowed {
                            Button("Allow…") { SystemSettings.reminders.open() }.buttonStyle(SecondaryButtonStyle(compact: true))
                        }
                        Switch(isOn: Binding(get: { settings.remindsOfThoughts }, set: remind), label: "Add thoughts to Reminders")
                    }
                }
            }
        }
    }

    /// macOS asks for permission now and not at the first thought, when nobody looks.
    private func remind(_ isOn: Bool) {
        settings.remindsOfThoughts = isOn
        if isOn { Task { await reminders.loadLists() } }
    }

    private func row(_ steps: [PressPattern.Step], _ title: String, _ detail: String, isOn: Binding<Bool>? = nil, hasDivider: Bool = true) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                PressPattern(steps: steps)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text(detail).font(.system(size: 13)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                if let isOn { Switch(isOn: isOn, label: title) }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            if hasDivider { Rectangle().fill(Palette.divider).frame(height: 1) }
        }
    }
}

/// When the button is pressed and when one talks, from left to right.
struct PressPattern: View {
    enum Step { case press, talk }
    let steps: [Step]

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                switch step {
                case .press: Circle().fill(Palette.orange).frame(width: 10, height: 10)
                case .talk:
                    HStack(spacing: 2.5) {
                        ForEach(Array([7, 14, 20, 11, 16, 8].enumerated()), id: \.offset) { _, height in
                            RoundedRectangle(cornerRadius: 1.5).fill(Palette.muted.opacity(0.55)).frame(width: 3, height: CGFloat(height))
                        }
                    }
                    .padding(.horizontal, 2)
                }
            }
        }
        .frame(width: 112, height: 44)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.illustrationBg))
        .accessibilityHidden(true)
    }
}
