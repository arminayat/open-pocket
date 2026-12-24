import Combine
import Foundation

/// Asks after some hours whether a recording should still be running, because a forgotten one fills the Pocket and empties
/// its battery. The question is planned when a recording starts and taken back when it ends. Main thread.
final class StillRecording {
    private static let id = "still-recording", category = "still-recording"

    private let ble: PocketBLE
    private let settings: SettingsStore
    /// They record for as long as they are on, and that's no accident.
    private let gestures: GestureController
    private var bag = Set<AnyCancellable>()

    init(ble: PocketBLE, settings: SettingsStore, gestures: GestureController) {
        self.ble = ble
        self.settings = settings
        self.gestures = gestures
    }

    func start(open: @escaping () -> Void) {
        Notifications.shared.register(Self.category, [
            .init(id: "still-recording.stop", title: "Stop recording", isDestructive: true) { [weak self] in self?.stop() },
            .init(id: "still-recording.keep", title: "Keep going") { [weak self] in self?.plan(again: true) },
        ])
        Notifications.shared.onOpen[Self.id] = open
        ble.$recorder.map(\.recording).removeDuplicates()
            .combineLatest(settings.$askAfterHours.removeDuplicates(), gestures.$status.map { $0 == .listening }.removeDuplicates())
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.plan() }.store(in: &bag)
    }

    private func plan(again: Bool = false) {
        guard ble.recorder.recording, settings.askAfterHours > 0, !gestures.isListening else {
            return Notifications.shared.cancel(Self.id)
        }
        Notifications.shared.ask()
        let question = ble.recorder.question(hours: settings.askAfterHours, again: again)
        Notifications.shared.show(Self.id, title: "Still recording?", body: question.body, category: Self.category, in: question.seconds)
    }

    private func stop() {
        guard ble.recorder.recording else {
            return Notifications.shared.show("still-recording.failed", title: "Your Pocket didn’t stop",
                                             body: "It isn’t connected to this Mac. Press the button on it.")
        }
        let since = ble.recorder.since
        ble.stopRecording()
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [ble] in
            // Gestures that waited for the end record again by now.
            guard ble.recorder.recording, ble.recorder.since == since else { return }
            Notifications.shared.show("still-recording.failed", title: "Your Pocket didn’t stop", body: "Press the button on it.")
        }
    }
}
