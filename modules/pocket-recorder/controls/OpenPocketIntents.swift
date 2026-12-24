import AppIntents
#if canImport(PocketRecorder)
internal import PocketRecorder
#endif

// Compiled into the app and into the controls extension by `plugins/with-controls.js`. iOS runs all of it in the app, which
// it starts without a window if need be; the extension only draws the buttons.

struct StartRecordingIntent: AppIntent {
  static let title: LocalizedStringResource = "Start Recording"
  // Apple refuses the whole build when a text for Siri or Shortcuts names one of its products, such as "iPhone".
  static let description = IntentDescription("Starts a recording on your Pocket. Keep it close by.")

  func perform() async throws -> some IntentResult {
    try await Recorder.start()
    return .result()
  }
}

struct StopRecordingIntent: AppIntent {
  static let title: LocalizedStringResource = "Stop Recording"
  static let description = IntentDescription("Stops the recording that is running on your Pocket.")

  func perform() async throws -> some IntentResult {
    try await Recorder.stop()
    return .result()
  }
}

// Lets a button on the Lock Screen show what the Pocket does.
@available(iOS 17.0, *) extension StartRecordingIntent: LiveActivityIntent {}
@available(iOS 17.0, *) extension StopRecordingIntent: LiveActivityIntent {}

struct RecorderProblem: Error, CustomLocalizedStringResourceConvertible {
  let message: String
  var localizedStringResource: LocalizedStringResource { "\(message)" }
}

private enum Recorder {
  static func start() async throws {
    #if canImport(PocketRecorder)
    try await explained { try await RecorderCenter.shared.start() }
    #endif
  }
  static func stop() async throws {
    #if canImport(PocketRecorder)
    try await explained { try await RecorderCenter.shared.stop() }
    #endif
  }
}

/// Siri and Shortcuts only show the message of errors that bring one of this kind.
func explained<T>(_ work: () async throws -> T) async throws -> T {
  do { return try await work() } catch { throw RecorderProblem(message: error.localizedDescription) }
}
