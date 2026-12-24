import Foundation

/// A transcript written by another app: plain text, text with times and names, or subtitles. Times and names are kept
/// where the text has them. The same rules as `src/lib/transcription/import-text.ts`.
enum TranscriptImport {
    private static let cue = regex("^(?:(\\d+):)?(\\d{1,2}):(\\d{2})[.,](\\d{1,3})\\s*-->\\s*(?:(\\d+):)?(\\d{1,2}):(\\d{2})[.,](\\d{1,3})")
    /// The same on one line with the words, as Whisper prints it: `[00:00.000 --> 00:05.000]  Hello`.
    private static let inlineCue = regex("^\\[([\\d:.,]+\\s*-->\\s*[\\d:.,]+)\\]\\s*(.*)$")
    /// `[0:12]`, `(00:12)`, `00:00:12`, `0:12 -` or `(0:12 - 0:15)` at the start of a line.
    private static let stamp = regex("^[\\[(]?(?:(\\d{1,2}):)?(\\d{1,2}):([0-5]\\d)(?:[.,]\\d+)?(?:\\s*[-–—]\\s*(?:\\d{1,2}:)?\\d{1,2}:[0-5]\\d(?:[.,]\\d+)?)?[\\])]?\\s*[-–—:]?\\s*")
    /// A name and a time above the words or before them: `Anna Berg  0:12`, `Anna (0:12): Hello`.
    private static let head = regex("^([^\\s:.!?,;\\[(][^:.!?,;\\[(]{0,39}?):?\\s+(?:((?:\\d{1,2}:)?\\d{1,2}:[0-5]\\d)|[\\[(]((?:\\d{1,2}:)?\\d{1,2}:[0-5]\\d)(?:[.,]\\d+)?[\\])]:?\\s*(.*))$")
    /// Who speaks in WebVTT: `<v Anna Berg>Hello</v>`.
    private static let voice = regex("^<v(?:\\.[^\\s>]*)?\\s+([^>]+)>")
    /// A short name before a colon, as in `Anna Berg: Hello`.
    private static let name = regex("^([^\\s:.!?,;][^:.!?,;\\n]{0,39}):\\s+(?=\\S)")

    static func read(_ raw: String) -> TranscriptText {
        let rows = rows(of: raw)
        let hasCues = rows.contains { match(cue, $0) != nil }
        var lines = hasCues ? subtitles(rows) : stamped(rows) ?? TranscriptText.split(rows.joined(separator: "\n"))
        var names: [String] = []
        let named = lines.filter { match(name, $0.text) != nil }.count
        // One line with a colon is a sentence; names come with most lines, or at least with several.
        if named >= 2, named * 4 >= lines.count {
            var speaker: Int?
            let spoken = lines.map { line in
                var next = line
                if let found = match(name, line.text) {
                    let who = String(found[1].trimmingCharacters(in: .whitespaces).prefix(TranscriptText.maxSpeakerName))
                    if !names.contains(who) { names.append(who) }
                    speaker = names.firstIndex(of: who)
                    next.text = String(line.text.dropFirst(found[0].count))
                }
                next.speaker = speaker
                return next
            }
            // So many are headings, such as numbered questions or dates.
            if names.count <= TranscriptText.maxSpeakers { lines = spoken } else { names = [] }
        }
        if hasCues { lines = joined(lines) }
        // “Speaker 1” is what an unnamed speaker is called here anyway.
        return TranscriptText(lines: lines, speakers: names.enumerated().map { $1 == "Speaker \($0 + 1)" ? "" : $1 })
    }

    /// Puts what other apps write into the forms read below.
    private static func rows(of raw: String) -> [String] {
        let rows = raw.replacingOccurrences(of: "\u{feff}", with: "").replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").replacingOccurrences(of: "**", with: "").components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .flatMap { row in match(inlineCue, row).map { [$0[1], $0[2]] } ?? [row] }
        let filled = rows.filter { !$0.isEmpty }, found = filled.map { match(head, $0) }
        // A heading has words after it; a list of names and times has not.
        let heads = filled.indices.filter { found[$0].map { !$0[4].isEmpty } ?? false || (found[$0] != nil && $0 + 1 < filled.count && found[$0 + 1] == nil) }.count
        guard heads >= 2, heads * 4 >= filled.count else { return rows }
        return rows.map { row in
            match(head, row).map { "\($0[2].isEmpty ? $0[3] : $0[2]) \($0[1]): \($0[4])".trimmingCharacters(in: .whitespaces) } ?? row
        }
    }

    /// Subtitles (SRT, WebVTT): every cue has its own times.
    private static func subtitles(_ rows: [String]) -> [TranscriptLine] {
        var cues: [TranscriptLine] = [], isOpen = false
        for row in rows {
            if let time = match(cue, row) {
                cues.append(TranscriptLine(text: "", start: seconds(time[1], time[2], time[3], time[4]), end: seconds(time[5], time[6], time[7], time[8])))
                isOpen = true
            } else if row.isEmpty { isOpen = false } else if isOpen {
                let who = match(voice, row).map { ($0[1].filter { !":.!?,;".contains($0) }).trimmingCharacters(in: .whitespaces) + ": " } ?? ""
                let words = who + row.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
                    .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                cues[cues.count - 1].text = "\(cues[cues.count - 1].text) \(words)".trimmingCharacters(in: .whitespaces)
            }
        }
        return cues.filter { !$0.text.isEmpty }
    }

    /// Lines that start with a time. Nil when too few of them do.
    private static func stamped(_ rows: [String]) -> [TranscriptLine]? {
        let filled = rows.filter { !$0.isEmpty }
        let count = filled.filter { match(stamp, $0) != nil }.count
        guard count > 0, count * 4 >= filled.count else { return nil }
        var lines: [TranscriptLine] = []
        for row in filled {
            if let time = match(stamp, row) {
                lines.append(TranscriptLine(text: String(row.dropFirst(time[0].count)).trimmingCharacters(in: .whitespaces),
                                            start: seconds(time[1], time[2], time[3])))
            } else if lines.isEmpty {
                lines.append(TranscriptLine(text: row))
            } else {
                // Some apps put the time, or the time and the name, on a line of its own above the words.
                lines[lines.count - 1].text = "\(lines[lines.count - 1].text) \(row)".trimmingCharacters(in: .whitespaces)
            }
        }
        return lines
    }

    /// Subtitles break sentences to fit a screen; this puts them back together.
    private static func joined(_ cues: [TranscriptLine]) -> [TranscriptLine] {
        var lines: [TranscriptLine] = []
        for cue in cues {
            if var last = lines.last {
                let pause = (cue.start ?? 0) - (last.end ?? 0), length = last.text.utf16.count
                let ends = last.text.range(of: "[.!?…。！？][\"'”’»)\\]]*$", options: .regularExpression) != nil
                let isNew = cue.speaker != last.speaker || pause >= 2 || length + cue.text.utf16.count > 300
                    || (ends && (length >= 120 || (pause >= 0.7 && length >= 40)))
                if !isNew {
                    last.text += " " + cue.text
                    last.end = max(last.end ?? 0, cue.end ?? 0)
                    lines[lines.count - 1] = last
                    continue
                }
            }
            lines.append(cue)
        }
        return lines
    }

    private static func seconds(_ hours: String, _ minutes: String, _ rest: String, _ fraction: String = "0") -> Double {
        (Double(hours) ?? 0) * 3600 + (Double(minutes) ?? 0) * 60 + (Double(rest) ?? 0) + (Double("0.\(fraction)") ?? 0)
    }

    private static func regex(_ pattern: String) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern) }

    /// The whole match and its groups; a group that isn't there is empty.
    private static func match(_ regex: NSRegularExpression, _ text: String) -> [String]? {
        guard let found = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<found.numberOfRanges).map { Range(found.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }
}
