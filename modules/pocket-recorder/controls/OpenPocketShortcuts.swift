import AppIntents
internal import PocketRecorder

// Actions for the Shortcuts app and Siri. Only in the app.

enum ChosenRecording: String, AppEnum {
  case withoutTranscript, newest
  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Recording"
  static let caseDisplayRepresentations: [ChosenRecording: DisplayRepresentation] = [
    .withoutTranscript: "Newest without a transcript", .newest: "Newest",
  ]
}

struct GetRecordingIntent: AppIntent {
  static let title: LocalizedStringResource = "Get Recording"
  static let description = IntentDescription("Gives the audio of your newest recording to the next action, for example Transcribe Audio.")

  @Parameter(title: "Recording", default: .withoutTranscript) var recording: ChosenRecording
  static var parameterSummary: some ParameterSummary { Summary("Get recording: \(\.$recording)") }

  func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
    let url = try await explained { try await RecorderCenter.shared.audioForShortcut(withoutTranscript: recording == .withoutTranscript) }
    return .result(value: IntentFile(fileURL: url, filename: "Recording.mp3", type: .mp3))
  }
}

struct SaveTranscriptIntent: AppIntent {
  static let title: LocalizedStringResource = "Save Transcript"
  static let description = IntentDescription("Saves text as the transcript of the recording that Get Recording gave to this shortcut.")

  @Parameter(title: "Text") var text: String
  static var parameterSummary: some ParameterSummary { Summary("Save \(\.$text) as the transcript") }

  func perform() async throws -> some IntentResult {
    try await explained { try await RecorderCenter.shared.saveTranscriptFromShortcut(text) }
    return .result()
  }
}

struct OpenPocketShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(intent: StartRecordingIntent(), phrases: ["Start recording with \(.applicationName)", "Record with \(.applicationName)"],
                shortTitle: "Start Recording", systemImageName: "record.circle")
    AppShortcut(intent: StopRecordingIntent(), phrases: ["Stop recording with \(.applicationName)"],
                shortTitle: "Stop Recording", systemImageName: "stop.circle")
  }
}
