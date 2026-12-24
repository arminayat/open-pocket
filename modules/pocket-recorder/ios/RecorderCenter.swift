import Foundation
import Security
import UIKit

/// Brings the recorder service into the app: time from iOS, the reminder, the Live Activity, Shortcuts, and the app's
/// JavaScript while it runs. The only door for the controls and Shortcuts actions in `controls/`.
@MainActor
public final class RecorderCenter {
  public static let shared = RecorderCenter()

  let reminder = RecordingReminder()
  let desk: ShortcutsDesk
  private(set) var service: RecorderService!
  private var link: BluetoothLink!
  private var time = UIBackgroundTaskIdentifier.invalid
  /// Passes something on to the app's JavaScript, once that runs.
  var tell: ((_ event: String, [String: Any?]) -> Void)?
  /// The app is open and holds the recorder itself.
  private var appIsInCharge = false

  private init() {
    let files = FileManager.default
    let folder = files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("pocket-recorder", isDirectory: true)
    let recordings = files.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("recordings", isDirectory: true)
    let store = RecorderStore(folder: folder)
    desk = ShortcutsDesk(folder: folder, recordings: recordings, store: store)
    link = BluetoothLink { [weak self] in self?.service.lost() }
    service = RecorderService(store: store, link: link, hooks: RecorderService.Hooks(
      key: { RecorderKey.load() },
      stayAwake: { [weak self] in self?.stayAwake($0) },
      recording: { [weak self] in self?.changed($0, inReach: $1) },
      // Only an app that waits for it shows how far it is.
      receiving: { [weak self] in
        guard let self, self.appIsInCharge else { return }
        self.tell?("onReceiving", ["id": $0?.file.id, "received": $0?.received, "expected": $0?.expected])
      },
      disconnected: { [weak self] in self?.tell?("onDisconnect", [:]) },
      forward: { [weak self] id, command in
        guard let self, self.appIsInCharge, let tell = self.tell else { return false }
        tell("onCommand", ["id": id, "command": command.rawValue])
        return true
      }))
    let center = NotificationCenter.default
    center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
      MainActor.assumeIsolated { RecorderCenter.shared.left() }
    }
    center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
      MainActor.assumeIsolated { RecorderCenter.shared.returned() }
    }
  }

  // MARK: - The app comes and goes

  /// iOS starts the app without a window when something happened on the connection it kept, and for controls, Shortcuts and
  /// notification buttons. Then no JavaScript runs.
  func launched(byBluetooth: Bool) {
    reminder.register()
    guard service.store.setup != nil else { return }
    link.prepare()
    if byBluetooth { return service.resume(woken: true) }
    Task {
      try? await Task.sleep(for: .seconds(3))
      if !appIsInCharge, UIApplication.shared.applicationState == .background { service.resume() }
    }
  }
  /// An app that is still looking for the recorder passes it on when it's done. Until then iOS must not pause it, or nothing
  /// arrives while it's closed. An attempt takes 20 seconds at most; iOS gives about 30.
  private func left() {
    guard service.store.setup != nil else { return }
    if appIsInCharge { stayAwake(true) } else { service.resume() }
  }
  private func returned() {
    if appIsInCharge { stayAwake(false) }
  }
  func configure(_ setup: RecorderSetup?, key: String?) throws {
    let hours = service.store.setup?.reminderHours
    RecorderKey.save(key)
    try service.apply(setup)
    if hours != setup?.reminderHours { planAgain() }
  }
  func askForAlerts() async -> Bool {
    let isAllowed = await reminder.ask()
    if isAllowed { planAgain() }
    return isAllowed
  }
  /// For the recording that is running already.
  private func planAgain() {
    guard case .recording(let since) = service.state else { return }
    reminder.start(since: since ?? Date(), hours: service.store.setup?.reminderHours ?? 0)
  }
  var arrivals: [[String: Any]] {
    service.store.arrivals().map {
      ["id": $0.file.id, "date": $0.file.date, "timestamp": $0.file.stamp, "durationSeconds": $0.file.seconds,
       "bytes": $0.bytes, "uri": service.store.audio(of: $0.file).absoluteString]
    }
  }

  func resume() {
    appIsInCharge = false
    service.resume()
  }
  func pause() async -> Bool {
    appIsInCharge = true
    return await service.pause()
  }

  private func stayAwake(_ on: Bool) {
    if on, time == .invalid {
      time = UIApplication.shared.beginBackgroundTask(withName: "Pocket") { MainActor.assumeIsolated { RecorderCenter.shared.stayAwake(false) } }
    } else if !on, time != .invalid {
      UIApplication.shared.endBackgroundTask(time)
      time = .invalid
    }
  }

  private func changed(_ state: RecordingState, inReach: Bool) {
    switch state {
    case .idle:
      reminder.cancel()
      RecordingActivity.end(.init(phase: .stopped), after: 4)
    case .recording(let since):
      if inReach { reminder.start(since: since, hours: service.store.setup?.reminderHours ?? 0) }
      RecordingActivity.show(.init(phase: inReach ? .recording : .away, since: since))
    }
  }
  var recording: [String: Any?] {
    guard case .recording(let since) = service.state else { return ["recording": false] }
    return ["recording": true, "since": since.map { $0.timeIntervalSince1970 * 1000 }]
  }

  // MARK: - Controls, Siri and Shortcuts

  /// Starts a recording, or shows the one that is running. Pressing it twice never ends a recording.
  public func start() async throws {
    if service.state == .idle { RecordingActivity.show(.init(phase: .connecting)) }
    do {
      try await service.perform(.start)
      if case .recording(let since) = service.state { RecordingActivity.show(.init(phase: .recording, since: since)) }
    } catch {
      RecordingActivity.end(.init(phase: .failed, message: error.localizedDescription), after: 8)
      await RecordingActivity.settled()
      throw error
    }
    await RecordingActivity.settled()
  }
  public func stop() async throws {
    do { try await service.perform(.stop) } catch {
      if case .recording(let since) = service.state { RecordingActivity.show(.init(phase: .away, since: since)) }
      await RecordingActivity.settled()
      throw error
    }
    // Also when it had stopped by itself.
    RecordingActivity.end(.init(phase: .stopped), after: 4)
    await RecordingActivity.settled()
  }
  /// The audio of the newest recording, or of the newest one without a transcript.
  public func audioForShortcut(withoutTranscript: Bool) throws -> URL { try desk.recording(withoutText: withoutTranscript) }
  public func saveTranscriptFromShortcut(_ text: String) throws {
    try desk.take(text)
    tell?("onText", [:])
  }
}

/// The app's own key can't be read while the iPhone is locked, so the service has a copy that can. It never leaves this iPhone.
enum RecorderKey {
  private static let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "openpocket.recorder", kSecAttrAccount: "device-key"]

  static func save(_ key: String?) {
    guard key != load() else { return }
    SecItemDelete(item as CFDictionary)
    guard let key else { return }
    SecItemAdd(item.merging([kSecValueData: Data(key.utf8), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 } as CFDictionary, nil)
  }
  static func load() -> String? {
    var found: CFTypeRef?
    guard SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }
}
