import UIKit
import UserNotifications

/// "Still recording?" some hours after a recording began, with a button that stops it. Planned when it begins, so it also
/// comes when the Pocket was left somewhere out of reach.
@MainActor
final class RecordingReminder: NSObject {
  private static let ids = (1...3).map { "still-recording-\($0)" }
  nonisolated private static let category = "openpocket.recording"
  private let center = UNUserNotificationCenter.current()
  private var plan = 0

  /// Buttons on notifications only work when this happens while the app starts.
  func register() {
    center.delegate = self
    center.setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: [
      UNNotificationAction(identifier: "stop", title: "Stop recording", options: []),
      UNNotificationAction(identifier: "keep", title: "Keep going", options: []),
    ], intentIdentifiers: [])])
  }

  func access() async -> String {
    switch await center.notificationSettings().authorizationStatus {
    case .notDetermined: return "undecided"
    case .denied: return "denied"
    default: return "granted"
    }
  }
  func ask() async -> Bool { (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false }

  func start(since: Date?, hours: Int) {
    plan += 1
    let mine = plan
    Task {
      // iOS may have started the app again in the middle of a recording. The first plan is still the right one.
      if since == nil, await center.pendingNotificationRequests().contains(where: { Self.ids.contains($0.identifier) }) { return }
      let allowed = await access() == "granted"
      guard mine == plan else { return }
      center.removePendingNotificationRequests(withIdentifiers: Self.ids)
      guard hours > 0, allowed else { return }
      let begin = since ?? Date()
      for (index, id) in Self.ids.enumerated() {
        let passed = hours * (index + 1)
        let left = begin.addingTimeInterval(Double(passed) * 3600).timeIntervalSinceNow
        guard left > 1 else { continue }
        let content = UNMutableNotificationContent()
        content.title = "Still recording?"
        let time = passed == 1 ? "1 hour" : "\(passed) hours"
        content.body = since == nil ? "Your Pocket has been recording for more than \(time)." : "Your Pocket started recording \(time) ago."
        content.sound = .default
        content.categoryIdentifier = Self.category
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: left, repeats: false)))
        if mine != plan { center.removePendingNotificationRequests(withIdentifiers: Self.ids); return }
      }
    }
  }

  func cancel() {
    plan += 1
    center.removePendingNotificationRequests(withIdentifiers: Self.ids)
    center.removeDeliveredNotifications(withIdentifiers: Self.ids)
  }

  private func tell(_ title: String, _ message: String) async {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = message
    try? await center.add(UNNotificationRequest(identifier: "recorder-problem", content: content, trigger: nil))
  }
}

/// Not the `async` versions: those report back from another thread, and iOS ends the app for that.
extension RecordingReminder: UNUserNotificationCenterDelegate {
  nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                          withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
    done([.banner, .list, .sound])
  }
  nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                          withCompletionHandler done: @escaping () -> Void) {
    let answer = response.actionIdentifier
    Task { @MainActor in
      if answer == "stop" {
        do { try await RecorderCenter.shared.stop() } catch { await tell("Your Pocket didn’t stop", error.localizedDescription) }
      } else if answer == UNNotificationDefaultActionIdentifier, let list = URL(string: "openpocket://recordings") {
        // The recording and its Stop button are at the top of the list.
        UIApplication.shared.open(list, options: [:], completionHandler: nil)
      }
      done()
    }
  }
}
