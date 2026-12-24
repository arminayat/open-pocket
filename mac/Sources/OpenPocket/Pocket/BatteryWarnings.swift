import Foundation

/// A notification when the Pocket's battery reaches 20%, and again at 10%. Charging past 30% resets
/// them. What was already sent survives a relaunch, so the same warning doesn't repeat.
final class BatteryWarnings {
    static let thresholds = [20, 10]
    static let resetLevel = 30
    static let lowLevel = 20
    private static let warnedKey = "batteryWarnedAt"

    private let settings: SettingsStore

    init(settings: SettingsStore) {
        self.settings = settings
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
        if settings.batteryWarnings { Notifications.shared.ask() }
    }

    func update(level: Int?) {
        guard let level else { return }
        let defaults = UserDefaults.standard
        let before = defaults.object(forKey: Self.warnedKey) as? Int
        let (warn, warnedAt) = Self.step(level: level, warnedAt: before)
        if warnedAt != before { defaults.set(warnedAt, forKey: Self.warnedKey) }
        guard let warn, settings.batteryWarnings else { return }
        Notifications.shared.show("battery", title: "Pocket battery at \(level)%",
                                  body: warn <= 10 ? "Charge it now, before it runs out mid-recording."
                                      : "Charge it soon so it’s ready the next time you press the button.")
        log.info("battery warning at \(warn, privacy: .public)%")
    }
}
