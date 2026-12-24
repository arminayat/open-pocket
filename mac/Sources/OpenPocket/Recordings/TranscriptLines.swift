import Foundation

/// One line of a transcript: what was said, when and by whom.
struct TranscriptLine: Equatable {
    var text: String
    /// Seconds from the start; nil when the app that transcribed it gave no times.
    var start: Double?
    var end: Double?
    /// Position in the transcript's `speakers`; nil when nobody told the speakers apart.
    var speaker: Int?
}

/// A transcript as it is stored: a line break between lines, and what is known about each line.
/// The same rules as Open Pocket on iPhone (`src/lib/transcription/lines.ts`).
struct TranscriptText: Equatable {
    var text: String
    /// Start, end (milliseconds) and speaker of each line, -1 where unknown. Empty when nothing is known.
    var marks: [Int] = []
    /// Names by speaker number; an empty name is shown as `Speaker 1`.
    var speakers: [String] = []

    static let maxSpeakers = 40
    static let maxSpeakerName = 60

    init(text: String, marks: [Int] = [], speakers: [String] = []) {
        self.text = text
        self.marks = marks
        self.speakers = speakers
    }

    /// The stored form of some lines. Speakers nobody speaks as any more are dropped, and equal names become one speaker.
    /// With more speakers than a transcript can hold, the rest are unknown.
    init(lines: [TranscriptLine], speakers: [String] = []) {
        var names: [String] = []
        var position: [Int: Int?] = [:]
        let kept = lines.compactMap { line -> TranscriptLine? in
            var next = line
            next.text = Self.oneLine(line.text)
            guard !next.text.isEmpty else { return nil }
            guard let speaker = line.speaker else { return next }
            if position[speaker] == nil {
                let given = speakers.indices.contains(speaker) ? speakers[speaker] : ""
                let name = String(Self.oneLine(given).prefix(Self.maxSpeakerName))
                if let known = name.isEmpty ? nil : names.firstIndex(of: name) { position[speaker] = known }
                else if names.count < Self.maxSpeakers { names.append(name); position[speaker] = names.count - 1 }
                else { position[speaker] = .some(nil) }
            }
            next.speaker = position[speaker] ?? nil
            return next
        }
        text = kept.map(\.text).joined(separator: "\n")
        guard kept.contains(where: { $0.start != nil || $0.speaker != nil }) else { return }
        marks = kept.flatMap { [Self.mark($0.start), Self.mark($0.end), $0.speaker ?? -1] }
        self.speakers = names
    }

    /// The lines; a text saved without marks is split into readable ones.
    var lines: [TranscriptLine] {
        guard !marks.isEmpty else { return Self.split(text) }
        return text.components(separatedBy: "\n").enumerated().map { index, line in
            let mark = marks[(index * 3)..<(index * 3 + 3)].map { $0 }
            return TranscriptLine(text: line, start: mark[0] < 0 ? nil : Double(mark[0]) / 1000,
                                  end: mark[1] < 0 ? nil : Double(mark[1]) / 1000, speaker: mark[2] < 0 ? nil : mark[2])
        }
    }

    /// Marks must describe exactly the text's lines; anything else is dropped rather than shown at the wrong place.
    static func validMarks(_ marks: [Int], text: String, speakers: Int) -> Bool {
        marks.count == text.components(separatedBy: "\n").count * 3
            && marks.enumerated().allSatisfy { $1 >= -1 && ($0 % 3 != 2 || $1 < speakers) }
    }

    static func validSpeakers(_ names: [String]) -> Bool {
        names.count <= maxSpeakers && names.allSatisfy { name in
            name.utf16.count <= maxSpeakerName && !name.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7f }
        }
    }

    // MARK: Speakers

    /// Names there are and positions lines refer to, whichever is more.
    var speakerCount: Int { max(speakers.count, (stride(from: 2, to: marks.count, by: 3).map { marks[$0] }.max() ?? -1) + 1) }

    func name(of speaker: Int) -> String {
        speakers.indices.contains(speaker) && !speakers[speaker].isEmpty ? speakers[speaker] : "Speaker \(speaker + 1)"
    }

    /// The lines where speakers without a name speak for the first time.
    var firstUnnamed: Set<Int> {
        var found: [Int: Int] = [:]
        for (line, at) in stride(from: 2, to: marks.count, by: 3).enumerated() where marks[at] >= 0 && found[marks[at]] == nil { found[marks[at]] = line }
        return Set(found.filter { !speakers.indices.contains($0.key) || speakers[$0.key].isEmpty }.values)
    }

    // MARK: Corrections

    enum Voice: Equatable { case same, nobody, speaker(Int), named(String) }

    /// One line corrected: its words, or who said it. An emptied line disappears.
    func editing(_ index: Int, text: String, voice: Voice = .same) -> TranscriptText {
        var lines = lines, names = speakers
        guard lines.indices.contains(index) else { return self }
        lines[index].text = text
        switch voice {
        case .same: break
        case .nobody: lines[index].speaker = nil
        case .speaker(let speaker): lines[index].speaker = speaker
        case .named(let name):
            // A speaker without a name yet is shown as “Speaker 1” and keeps that position.
            let next = max(names.count, (lines.compactMap(\.speaker).max() ?? -1) + 1)
            while names.count < next { names.append("") }
            names.append(name)
            lines[index].speaker = next
        }
        return TranscriptText(lines: lines, speakers: names)
    }

    /// Names a speaker in the whole transcript. The name of another speaker makes them one person.
    func naming(_ speaker: Int, _ name: String) -> TranscriptText {
        var names = speakers
        while names.count <= speaker { names.append("") }
        names[speaker] = name
        return TranscriptText(lines: lines, speakers: names)
    }

    func correcting(_ wrong: String, _ right: String) -> TranscriptText {
        let changed = WordCorrections.replace(text, wrong, right)
        return changed.count == 0 ? self : TranscriptText(text: changed.text, marks: marks, speakers: speakers)
    }

    /// With every word the person has corrected before.
    func correcting(_ corrections: [WordCorrection]) -> TranscriptText {
        corrections.reduce(self) { text, item in item.right.map { text.correcting(item.wrong, $0) } ?? text }
    }

    // MARK: Reading

    /// Text for reading elsewhere: each speaker's turn starts with their name, and with its time when `times` is on.
    func readable(times: Bool = false) -> String {
        let lines = lines
        func time(_ line: TranscriptLine) -> String { times ? line.start.map { "[\(RecordingNote.clock($0))] " } ?? "" : "" }
        guard lines.contains(where: { $0.speaker != nil }) else { return lines.map { time($0) + $0.text }.joined(separator: "\n") }
        var turns: [(head: String, speaker: Int?, text: [String])] = []
        for line in lines {
            if let last = turns.last, last.speaker == line.speaker { turns[turns.count - 1].text.append(line.text); continue }
            let head = (time(line) + (line.speaker.map(name) ?? "")).trimmingCharacters(in: .whitespaces)
            turns.append((head, line.speaker, [line.text]))
        }
        return turns.map { ($0.head.isEmpty ? "" : "\($0.head): ") + $0.text.joined(separator: " ") }.joined(separator: "\n")
    }

    /// The line being spoken at a moment: the last one that has started.
    static func line(at seconds: Double, in lines: [TranscriptLine]) -> Int? {
        var found: Int?
        for (index, line) in lines.enumerated() {
            guard let start = line.start else { continue }
            if start > seconds + 0.05 { break }
            found = index
        }
        return found
    }

    // MARK: Text without times

    private static let comfortable = 120
    private static let longest = 300

    /// Splits text without times into readable lines, keeping the line breaks it has. `forTimes` cuts finer, for lines
    /// that are about to get their times: a click on one should start near the words.
    static func split(_ text: String, forTimes: Bool = false) -> [TranscriptLine] {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n").flatMap { paragraph -> [String] in
                let line = oneLine(paragraph)
                guard paragraph.trimmingCharacters(in: .whitespaces).utf16.count > (forTimes ? comfortable : longest) else { return line.isEmpty ? [] : [line] }
                return sentences(line)
            }
            .map { TranscriptLine(text: $0) }
    }

    /// A few sentences per line, for a paragraph that is too long to read as one.
    private static func sentences(_ paragraph: String) -> [String] {
        var lines: [String] = [], line = ""
        let words = paragraph.replacingOccurrences(of: "([。！？])", with: "$1 ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace)
        for word in words {
            let length = line.utf16.count
            if !line.isEmpty, (length >= comfortable && endsSentence(line)) || length + word.utf16.count > longest {
                lines.append(line)
                line = ""
            }
            let joins = line.isEmpty || line.last.map(isUnspaced) == true || word.first.map(isUnspaced) == true
            line += joins ? String(word) : " \(word)"
        }
        return line.isEmpty ? lines : lines + [line]
    }

    private static func endsSentence(_ line: String) -> Bool {
        line.range(of: "[.!?…。！？][\"'”’»)\\]]*$", options: .regularExpression) != nil
    }

    /// Scripts written without spaces between words: Chinese, Japanese and Thai, with their punctuation.
    static func isUnspaced(_ character: Character) -> Bool {
        guard let value = character.unicodeScalars.first?.value else { return false }
        return (0x0e00...0x0e7f).contains(value) || (0x3000...0x30ff).contains(value) || (0x3400...0x4dbf).contains(value)
            || (0x4e00...0x9fff).contains(value) || (0xf900...0xfaff).contains(value) || (0xff00...0xffef).contains(value)
    }

    static func oneLine(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    private static func mark(_ seconds: Double?) -> Int { seconds.map { max(0, Int(($0 * 1000).rounded())) } ?? -1 }
}
