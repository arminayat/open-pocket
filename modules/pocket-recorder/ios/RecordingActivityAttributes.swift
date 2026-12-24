import ActivityKit
import Foundation

/// What the Lock Screen and the Dynamic Island show about a recording. Compiled into the app and into the controls
/// extension, which draws it (`controls/OpenPocketControls.swift`).
@available(iOS 16.2, *)
struct RecordingActivityAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    enum Phase: String, Codable { case connecting, recording, away, stopped, failed }
    var phase: Phase
    /// Unknown when the recording had started before anyone was listening.
    var since: Date?
    var message: String?
  }
}
