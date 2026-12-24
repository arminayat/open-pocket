import Foundation

extension LibraryRecording {
    /// `Wednesday, 23 December 2026 · 14:05 · 16m 5s`
    var when: String { when(withTime: true) }

    func when(withTime: Bool) -> String {
        [day.formatted(.dateTime.weekday(.wide).day().month(.wide).year()), withTime ? manifest.time : nil, duration].compactMap { $0 }.joined(separator: " · ")
    }

    /// The recording as text for a message or a mail: what matters first, the transcript last. As on the iPhone
    /// (`src/lib/export/share-text.ts`).
    var shareText: String {
        let (body, todos) = SummaryText.split(summary?.text ?? "")
        return [
            givenTitle.map { "\($0)\n\(when)" } ?? when,
            SummaryText.plain(body),
            todos.isEmpty ? "" : "To-dos\n" + todos.map { "- \($0.text)\($0.day.map { " (\($0))" } ?? "")" }.joined(separator: "\n"),
            written.map { "Notes\n\($0)" } ?? "",
            spoken == nil ? "" : "Transcript\n\(transcript?.transcript.readable() ?? "")",
        ].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

extension SummaryText {
    /// Without the Markdown a message app would show as signs.
    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "(?m)^#+\\s+", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\*\\*(.+?)\\*\\*|__(.+?)__", with: "$1$2", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension SummaryText.Todo {
    /// `Today`, `Tomorrow` or `Fri, 26 Dec`, with the year when it isn't this one.
    var day: String? { day(from: Date()) }

    func day(from now: Date) -> String? {
        guard let date = due.flatMap(SummaryText.components)?.date else { return nil }
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let next = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: next) { return "Tomorrow" }
        let day = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated)
        return date.formatted(calendar.isDate(date, equalTo: now, toGranularity: .year) ? day : day.year())
    }
}
