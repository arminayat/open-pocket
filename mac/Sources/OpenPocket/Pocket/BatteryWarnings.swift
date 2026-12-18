import Foundation
import UserNotifications

/// A notification when the Pocket's battery reaches 20%, and again at 10%. Charging past 30% resets
/// them. What was already sent survives a relaunch, so the same warning doesn't repeat.
final class BatteryWarnings: NSObject, UNUserNotificationCenterDelegate {
    static let thresholds = [20, 10]
    static let resetLevel = 30
    static let lowLevel = 20
    private static let warnedKey = "batteryWarnedAt"

    private let settings: SettingsStore
    private var asked = false

    init(settings: SettingsStore) {
        self.settings = settings
    }

    /// Notifications need a real app bundle; `swift run` and snapshot renders have none.
    private static var canNotify: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    /// The pure rule, checked offline: which threshold to warn about now, and what to remember.
    static func step(level: Int, warnedAt: Int?) -> (warn: Int?, warnedAt: Int?) {
        if level >= resetLevel { return (nil, nil) }
        guard let threshold = thresholds.filter({ level <= $0 && $0 < (warnedAt ?? .max) }).min() else {
            return (nil, warnedAt)
        }
        return (threshold, threshold)
    }

    /// Ask once, on the first connection, rather than at launch before anything is set up.
    func connected() {
        guard Self.canNotify, settings.batteryWarnings, !asked else { return }
        asked = true
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            log.info("battery notifications \(granted ? "allowed" : "not allowed", privacy: .public)")
        }
    }

    func update(level: Int?) {
        guard let level else { return }
        let defaults = UserDefaults.standard
        let before = defaults.object(forKey: Self.warnedKey) as? Int
        let (warn, warnedAt) = Self.step(level: level, warnedAt: before)
        if warnedAt != before { defaults.set(warnedAt, forKey: Self.warnedKey) }
        guard let warn, settings.batteryWarnings, Self.canNotify else { return }
        let content = UNMutableNotificationContent()
        content.title = "Pocket battery at \(level)%"
        content.body = warn <= 10 ? "Charge it now, before it runs out mid-recording."
            : "Charge it soon so it's ready the next time you press the button."
        content.sound = .default
        let request = UNNotificationRequest(identifier: "battery", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
        log.info("battery warning at \(warn, privacy: .public)%")
    }

    /// Show the banner even while Open Pocket is in front.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
