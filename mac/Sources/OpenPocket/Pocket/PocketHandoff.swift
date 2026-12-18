import AppKit
import CoreGraphics
import Foundation

/// Lets Open Pocket on iPhone have the Pocket while this Mac is locked or asleep. The Pocket talks
/// to one device at a time, so the Mac lets go on lock or sleep and connects again on unlock or wake,
/// unless the person released it by hand.
final class PocketHandoff {
    private let ble: PocketBLE
    private let settings: SettingsStore
    private var releasedForLock = false
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init(ble: PocketBLE, settings: SettingsStore) {
        self.ble = ble
        self.settings = settings
    }

    func start() {
        let distributed = DistributedNotificationCenter.default()
        let workspace = NSWorkspace.shared.notificationCenter
        observe(distributed, "com.apple.screenIsLocked") { $0.away() }
        observe(distributed, "com.apple.screenIsUnlocked") { $0.back() }
        observe(workspace, NSWorkspace.willSleepNotification.rawValue) { $0.away() }
        observe(workspace, NSWorkspace.didWakeNotification.rawValue) { handoff in
            // After a wake the screen is usually still locked; unlocking brings the Pocket back then.
            if !Self.screenIsLocked { handoff.back() }
        }
    }

    private func observe(_ center: NotificationCenter, _ name: String, _ run: @escaping (PocketHandoff) -> Void) {
        let token = center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
            if let self { run(self) }
        }
        observers.append((center, token))
    }

    private func away() {
        guard settings.releaseOnLock, !ble.released, ble.status != .noKey else { return }
        releasedForLock = true
        ble.release()
    }

    private func back() {
        guard releasedForLock else { return }
        releasedForLock = false
        ble.resume()
    }

    private static var screenIsLocked: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return session["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    deinit {
        for (center, token) in observers { center.removeObserver(token) }
    }
}
