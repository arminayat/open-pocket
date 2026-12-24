import Foundation

@MainActor func check(_ passed: Bool, _ what: String = "", file: StaticString = #fileID, line: UInt = #line) {
    Checks.count += 1
    guard passed else { print("FAILED at \(file):\(line) \(what)"); exit(1) }
}

/// Waits up to five seconds.
@MainActor func until(_ what: String, file: StaticString = #fileID, line: UInt = #line, _ condition: () -> Bool) async {
    for _ in 0..<1000 where !condition() { try? await Task.sleep(nanoseconds: 5_000_000) }
    check(condition(), what, file: file, line: line)
}

/// Every check for the Mac app that needs no Pocket, no Hex and no internet: `bash mac/Tests/run.sh`, or only some parts:
/// `bash mac/Tests/run.sh dictation "Pocket Mic"`. Made-up data only.
@main
enum Checks {
    @MainActor fileprivate static var count = 0

    @MainActor static func main() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        setenv("TZ", "Europe/Berlin", 1)
        NSTimeZone.resetSystemTimeZone()
        do {
            try part("keys", HotkeyChecks.run)
            try part("setup", SetupChecks.run)
            try part("gestures", GestureChecks.run)
            try part("live sound", SoundChecks.run)
            try await part("Pocket Mic", PlayerChecks.run)
            try await part("dictation", DictationChecks.run)
            try part("times and titles", RecordingsChecks.run)
            try part("transcripts", TextChecks.run)
            try part("library", LibraryChecks.run)
            try await part("changes", StoreChecks.run)
            try part("recorder card", StatusChecks.run)
            try await part("account", AccountChecks.run)
            try await part("downloads", DownloadChecks.run)
            try await part("Hex", HexChecks.run)
            try await part("thoughts", ThoughtChecks.run)
            try await part("notes export", ExportChecks.run)
            try await part("assistants", AssistantChecks.run)
        } catch { print("FAILED: \(error)"); exit(1) }
        print(names.isEmpty ? "All \(count) checks passed." : "\(count) checks passed.")
    }

    private static let names = CommandLine.arguments.dropFirst()

    @MainActor private static func part(_ name: String, _ run: () throws -> Void) throws {
        guard names.isEmpty || names.contains(name) else { return }
        let before = count
        try run()
        print("\(name): \(count - before)")
    }

    @MainActor private static func part(_ name: String, _ run: () async throws -> Void) async throws {
        guard names.isEmpty || names.contains(name) else { return }
        let before = count
        try await run()
        print("\(name): \(count - before)")
    }
}
