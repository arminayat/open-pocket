import ExpoModulesCore
import UIKit

public final class PocketRecorderModule: Module {
  struct SetupRecord: Record {
    @Field var peripheral = ""
    @Field var receives = false
    @Field var shares = false
    @Field var reminderHours = 0
    @Field var skip: [String] = []
    @Field var deletions: [String] = []
  }
  struct ShelvedRecord: Record {
    @Field var id = ""
    @Field var file = ""
    @Field var transcript: String?
  }

  public func definition() -> ModuleDefinition {
    Name("PocketRecorder")
    Events("onReceiving", "onCommand", "onDisconnect", "onText")

    OnCreate {
      Task { @MainActor [weak self] in
        RecorderCenter.shared.tell = { event, body in self?.sendEvent(event, body.compactMapValues { $0 }) }
      }
    }
    OnDestroy {
      Task { @MainActor in RecorderCenter.shared.tell = nil }
    }

    // Holding the recorder.
    AsyncFunction("configure") { (setup: SetupRecord?, key: String?) async throws in
      guard let setup else { return try await RecorderCenter.shared.configure(nil, key: nil) }
      guard let peripheral = UUID(uuidString: setup.peripheral) else { return }
      try await RecorderCenter.shared.configure(RecorderSetup(peripheral: peripheral, receives: setup.receives, shares: setup.shares,
        reminderHours: setup.reminderHours, skip: Set(setup.skip), deletions: Set(setup.deletions)), key: key)
    }
    AsyncFunction("resume") { () async in await RecorderCenter.shared.resume() }
    AsyncFunction("pause") { () async -> Bool in await RecorderCenter.shared.pause() }
    AsyncFunction("letGo") { () async in await RecorderCenter.shared.service.letGo() }
    AsyncFunction("cancelDownload") { () async in await RecorderCenter.shared.service.cancelDownload() }

    // Recordings.
    AsyncFunction("arrivals") { () async -> [[String: Any]] in await RecorderCenter.shared.arrivals }
    AsyncFunction("adopted") { (id: String) async in await RecorderCenter.shared.service.store.adopted(id) }
    AsyncFunction("noteRecording") { (recording: Bool, since: Double?, inReach: Bool) async in
      await RecorderCenter.shared.service.note(recording ? .recording(since: since.map { Date(timeIntervalSince1970: $0 / 1000) }) : .idle, inReach: inReach)
    }
    AsyncFunction("recording") { () async -> [String: Any] in await RecorderCenter.shared.recording.compactMapValues { $0 } }
    AsyncFunction("isAsked") { (id: Int) async -> Bool in await RecorderCenter.shared.service.isForwarded(id) }
    AsyncFunction("answer") { (id: Int, problem: String?) async in
      await RecorderCenter.shared.service.appAnswered(id, with: problem.map { PocketFault(kind: .unavailable, message: $0) })
    }

    // Shortcuts.
    AsyncFunction("shelve") { (list: [ShelvedRecord]) async throws in
      try await RecorderCenter.shared.desk.shelve(list.map { ShelvedRecording(id: $0.id, file: $0.file, transcript: $0.transcript) })
    }
    AsyncFunction("texts") { () async -> [[String: Any]] in
      await RecorderCenter.shared.desk.collected().map { name, text in
        ["name": name, "id": text.id, "text": text.text, "transcript": text.transcript as Any? ?? NSNull(), "savedAt": text.savedAt.timeIntervalSince1970 * 1000]
      }
    }
    AsyncFunction("textAdopted") { (name: String) async in await RecorderCenter.shared.desk.adopted(name) }

    // "Still recording?"
    AsyncFunction("alertAccess") { () async -> String in await RecorderCenter.shared.reminder.access() }
    AsyncFunction("askForAlerts") { () async -> Bool in await RecorderCenter.shared.askForAlerts() }
  }
}

public final class RecorderAppDelegate: ExpoAppDelegateSubscriber {
  public func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
    MainActor.assumeIsolated { RecorderCenter.shared.launched(byBluetooth: launchOptions?[.bluetoothCentrals] != nil) }
    return true
  }
}
