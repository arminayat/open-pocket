import Foundation
import UserNotifications

/// The app's notifications: asks for permission once, shows them, and hears which button was clicked. Main thread.
final class Notifications: NSObject, UNUserNotificationCenterDelegate {
    struct Button {
        let id: String
        let title: String
        var isDestructive = false
        let run: () -> Void
    }

    static let shared = Notifications()
    /// A click on a notification itself, by its identifier.
    var onOpen: [String: () -> Void] = [:]
    private var buttons: [String: () -> Void] = [:]
    private var categories: [String: UNNotificationCategory] = [:]
    private var hasAsked = false

    /// Notifications need a real app bundle; `swift run` and snapshot renders have none.
    static let isPossible = Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil

    /// Must happen before the app has finished launching, so a click that starts the app is heard too.
    func start() {
        if Self.isPossible { UNUserNotificationCenter.current().delegate = self }
    }

    /// Asks at a moment that explains itself, not at launch. `then` runs once the person answered.
    func ask(then show: @escaping () -> Void = {}) {
        guard Self.isPossible else { return }
        guard !hasAsked else { return show() }
        hasAsked = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            log.info("notifications \(granted ? "allowed" : "not allowed", privacy: .public)")
            DispatchQueue.main.async(execute: show)
        }
    }

    /// Buttons for the notifications of one category.
    func register(_ category: String, _ items: [Button]) {
        guard Self.isPossible else { return }
        for item in items { buttons[item.id] = item.run }
        categories[category] = UNNotificationCategory(
            identifier: category,
            actions: items.map { UNNotificationAction(identifier: $0.id, title: $0.title, options: $0.isDestructive ? .destructive : []) },
            intentIdentifiers: [])
        UNUserNotificationCenter.current().setNotificationCategories(Set(categories.values))
    }

    /// Shows a notification now or in a while. A later one with the same identifier replaces it.
    func show(_ id: String, title: String, body: String, category: String = "", in seconds: TimeInterval? = nil) {
        guard Self.isPossible else { return }
        let content = UNMutableNotificationContent()
        (content.title, content.body, content.sound, content.categoryIdentifier) = (title, body, .default, category)
        let trigger = seconds.map { UNTimeIntervalNotificationTrigger(timeInterval: max(1, $0), repeats: false) }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    func cancel(_ id: String) {
        guard Self.isPossible else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id])
    }

    /// Shows the banner even while Open Pocket is in front.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let run = response.actionIdentifier == UNNotificationDefaultActionIdentifier
            ? onOpen[response.notification.request.identifier] : buttons[response.actionIdentifier]
        DispatchQueue.main.async {
            run?()
            completionHandler()
        }
    }
}
