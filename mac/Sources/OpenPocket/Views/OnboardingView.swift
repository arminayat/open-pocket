import SwiftUI

/// Setup, one step at a time across the whole window, each with a drawing of what the step does.
/// Everything happens on this Mac; Open Pocket on iPhone is optional.
struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.isSnapshot) private var isSnapshot

    private var step: SetupStep { model.setupStep }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Palette.divider).frame(height: 1)
            HStack(alignment: .center, spacing: 44) {
                content.frame(width: 400, alignment: .leading)
                IllustrationPanel(scene: scene, height: 440)
                    .animation(.easeInOut(duration: 0.25), value: model.isDone(step))
            }
            .padding(.horizontal, 48).padding(.vertical, 24)
            .frame(maxWidth: 1180, maxHeight: .infinity)
            Rectangle().fill(Palette.divider).frame(height: 1)
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background)
    }

    @ViewBuilder
    private var content: some View {
        if isSnapshot {
            OnboardingStepContent(step: step)
        } else {
            ScrollView { OnboardingStepContent(step: step).padding(.vertical, 8) }
                .scrollIndicators(.never)
                .frame(maxHeight: 520)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Header and footer

    private var header: some View {
        HStack(spacing: 16) {
            Logo().fixedSize().padding(.leading, 70)
            Spacer()
            if !step.part.isEmpty { progress.fixedSize() }
            Spacer()
            Button(step == .done ? "Close" : "Set up later") { model.closeSetup() }
                .buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.muted)
                .help("Finish any time from Set up in the sidebar.")
        }
        .padding(.horizontal, 24).frame(height: 64)
    }

    private var progress: some View {
        HStack(spacing: 6) {
            ForEach(step.part, id: \.self) { task in
                let done = model.isDone(task)
                let current = task == step
                Button { model.setupStep = task } label: {
                    VStack(spacing: 6) {
                        Capsule().fill(current ? Palette.ink : done ? Palette.green : Palette.border)
                            .frame(width: 80, height: 4)
                        Text(OnboardingStepContent.shortTitle(task))
                            .font(.system(size: 11, weight: current ? .semibold : .regular))
                            .foregroundStyle(current ? Palette.ink : Palette.muted)
                            .lineLimit(1).fixedSize()
                    }
                    .frame(width: 80)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(OnboardingStepContent.shortTitle(task)), \(done ? "done" : current ? "current step" : "to do")")
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if step != .welcome {
                Button("Back") { move(-1) }.buttonStyle(SecondaryButtonStyle())
            }
            Spacer()
            if let hint = footerHint {
                Text(hint).font(.system(size: 13)).foregroundStyle(Palette.muted)
            }
            switch step {
            case .welcome:
                Button("Get started") { move(1) }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            case .connect where model.isDone(step) && isChoosing:
                onlyRecordings
                Button("Set up dictation") { model.setUpDictation() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            case .done:
                if isChoosing { onlyRecordings } else if model.settings.recordingsOnly {
                    Button("Set up dictation") { model.setUpDictation() }.buttonStyle(SecondaryButtonStyle())
                }
                Button("Start using Open Pocket") { model.closeSetup() }
                    .buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            default:
                if step == .accessibility && model.settings.app.viaHex && !model.accessibility {
                    Button("Skip") { move(1) }.buttonStyle(SecondaryButtonStyle())
                } else if model.isDone(step) {
                    Button("Continue") { move(1) }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
                } else {
                    Button("Skip for now") { move(1) }.buttonStyle(SecondaryButtonStyle())
                }
            }
        }
        .padding(.horizontal, 32).frame(height: 76)
    }

    /// Recordings have what they need, dictation doesn't yet: not everyone wants it.
    private var isChoosing: Bool { model.key != nil && !model.settings.recordingsOnly && !model.setupComplete }

    private var onlyRecordings: some View {
        Button("I only want my recordings") { model.useForRecordings() }.buttonStyle(SecondaryButtonStyle())
    }

    private var footerHint: String? {
        guard !step.part.isEmpty, !model.isDone(step) else { return nil }
        switch step {
        case .connect: return "Continues once your Pocket is connected."
        case .mic, .accessibility: return "This step updates by itself."
        default: return nil
        }
    }

    private func move(_ by: Int) {
        let steps = [.welcome] + model.setupTasks + [.done]
        guard let index = steps.firstIndex(of: step), steps.indices.contains(index + by) else { return }
        model.setupStep = steps[index + by]
    }

    // MARK: Drawing

    private var scene: IsoScene {
        switch step {
        case .welcome: return Illustration.welcome()
        case .account: return Illustration.account(saved: model.key != nil)
        case .connect: return connection
        case .mic: return Illustration.pocketMic(installed: model.micInstalled)
        // With Hex no hotkey is pressed, so the keys light up only once Accessibility is really allowed.
        case .accessibility: return Illustration.hotkey(model.settings.shortcut, allowed: model.accessibility)
        case .app:
            let app = model.settings.app
            let detail = !app.isChosen ? "None yet" : app.viaHex ? (model.dictation.hexState == .ready ? "Ready" : "Not ready yet")
                : model.settings.shortcut?.display ?? "No hotkey yet"
            return Illustration.dictationApp(appName: app.isChosen ? app.name : "Dictation app", detail: detail, ready: model.dictationAppDone)
        case .done: return model.setupComplete && !model.settings.recordingsOnly ? Illustration.ready() : connection
        }
    }

    private var connection: IsoScene {
        let isConnected = model.ble.status == .connected
        return Illustration.connect(connected: isConnected, value: isConnected
            ? [shortName, model.ble.battery.map { "\($0)%" }].compactMap { $0 }.joined(separator: " · ") : model.ble.status.label)
    }

    private var shortName: String {
        (model.ble.name ?? "Pocket").replacingOccurrences(of: #"_[0-9a-fA-F]{6,}$"#, with: "", options: .regularExpression)
    }
}
