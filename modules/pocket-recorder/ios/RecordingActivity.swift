import ActivityKit
import Foundation

/// The Live Activity while the Pocket records. iOS only lets the app begin one while it is open or carries out a control.
@MainActor
enum RecordingActivity {
  typealias State = RecordingActivityAttributes.ContentState
  private static var last: Task<Void, Never>?

  static func show(_ state: State) { enqueue { await update(state) } }
  /// Leaves the last word on the screen for a moment.
  static func end(_ state: State, after seconds: Double) { enqueue { await finish(state, after: seconds) } }
  /// A control has to wait for this, or iOS pauses the app before the screen changes.
  static func settled() async { await last?.value }

  /// One after the other, so an earlier state never replaces a later one.
  private static func enqueue(_ work: @escaping @MainActor () async -> Void) {
    last = Task { [last] in
      await last?.value
      await work()
    }
  }

  private static var running: [Activity<RecordingActivityAttributes>] {
    Activity<RecordingActivityAttributes>.activities.filter { [.active, .stale].contains($0.activityState) }
  }
  private static func update(_ state: State) async {
    var state = state
    state.since = state.since ?? running.first?.content.state.since
    let content = ActivityContent(state: state, staleDate: nil)
    if let current = running.first {
      await current.update(content)
    } else if state.phase != .away, ActivityAuthorizationInfo().areActivitiesEnabled {
      _ = try? Activity.request(attributes: RecordingActivityAttributes(), content: content)
    }
  }
  private static func finish(_ state: State, after seconds: Double) async {
    for activity in running {
      await activity.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .after(Date(timeIntervalSinceNow: seconds)))
    }
  }
}
