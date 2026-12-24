import Foundation

/// A word or name the person corrected and wants corrected in new transcripts too. A removed one stays as `right: nil`,
/// so other devices remove it as well.
struct WordCorrection: Equatable, Codable {
    var wrong: String
    var right: String?
    var updatedAt: String

    private enum CodingKeys: String, CodingKey { case wrong, right, updatedAt }
    init(wrong: String, right: String?, updatedAt: String) { self.wrong = wrong; self.right = right; self.updatedAt = updatedAt }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        wrong = try values.decode(String.self, forKey: .wrong)
        right = try values.decodeIfPresent(String.self, forKey: .right)
        updatedAt = try values.decode(String.self, forKey: .updatedAt)
    }
    /// `right: null` is written out: without it other devices would take the entry for a broken one.
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(wrong, forKey: .wrong)
        try values.encode(right, forKey: .right)
        try values.encode(updatedAt, forKey: .updatedAt)
    }
}

/// Corrects words the way Open Pocket on iPhone does (`src/lib/transcription/corrections.ts`).
enum WordCorrections {
    static let limit = 500
    static let maxLength = 80

    static func isValid(_ wrong: String, _ right: String) -> Bool {
        !wrong.trimmingCharacters(in: .whitespaces).isEmpty && wrong.utf16.count <= maxLength && right.utf16.count <= maxLength
            && wrong != right && !(wrong + right).contains(where: \.isNewline)
    }

    /// The newest decision about each word wins, whichever device it was made on.
    static func merge(_ known: [WordCorrection], _ found: [WordCorrection]) -> [WordCorrection] {
        var newest: [String: WordCorrection] = [:]
        for item in known + found where isValid(item.wrong, item.right ?? "") {
            let word = item.wrong.lowercased()
            if let current = newest[word], current.updatedAt >= item.updatedAt { continue }
            newest[word] = item
        }
        return Array(newest.values.sorted { ($1.updatedAt, $0.wrong) < ($0.updatedAt, $1.wrong) }.prefix(limit))
    }

    /// Replaces whole words only, whatever their capitals: `Katrin’s` changes, `Katrineholm` doesn’t. What already stands
    /// beside a wrong word isn’t written twice: with “Jon” corrected to “John Smith”, “Jon Smith” becomes “John Smith” too.
    static func replace(_ text: String, _ wrong: String, _ right: String) -> (text: String, count: Int) {
        let word = wrong.trimmingCharacters(in: .whitespacesAndNewlines), needle = lower(word), letters = lower(text)
        guard let first = word.first, letters.count >= needle.count else { return (text, 0) }
        var result = "", from = text.startIndex, done = 0, count = 0
        for at in 0...(letters.count - needle.count) where at >= done && letters[at] == needle[0] && letters[at...].starts(with: needle) {
            let found = String.Index(utf16Offset: at, in: text)..<String.Index(utf16Offset: at + needle.count, in: text)
            // Without the marks that belong to its last letter, as in “क” of “कि”, it is another word.
            guard String.Index(found.lowerBound, within: text) != nil, String.Index(found.upperBound, within: text) != nil,
                  starts(found, in: text), ends(found, in: text) else { continue }
            let after = longest(right.count - 1) { size in
                let next = text[found.upperBound...].prefix(size)
                return isSame(next, right.suffix(size)) && ends(next.startIndex..<next.endIndex, in: text)
            }
            let before = longest(right.count - 1 - after) { size in
                let last = text[from..<found.lowerBound].suffix(size)
                return isSame(last, right.prefix(size)) && starts(last.startIndex..<last.endIndex, in: text)
            }
            let place = text.index(found.lowerBound, offsetBy: -before)..<text.index(found.upperBound, offsetBy: after)
            // A word at the start of a sentence keeps its capital.
            let capital = text[place.lowerBound].isUppercase && !first.isUppercase
            let replacement = capital ? right.prefix(1).uppercased() + right.dropFirst() : right
            guard text[place] != replacement else { continue }
            result += text[from..<place.lowerBound] + replacement
            from = place.upperBound
            done = from.utf16Offset(in: text)
            count += 1
        }
        return count == 0 ? (text, 0) : (result + text[from...], count)
    }

    static func apply(_ corrections: [WordCorrection], to text: String) -> String {
        corrections.reduce(text) { current, item in item.right.map { replace(current, item.wrong, $0).text } ?? current }
    }

    /// The one word or short name an edit replaced, so the app can offer to fix it everywhere.
    static func changedWord(from before: String, to after: String) -> (wrong: String, right: String)? {
        let old = before.split(whereSeparator: \.isWhitespace), now = after.split(whereSeparator: \.isWhitespace)
        let start = zip(old, now).prefix { $0 == $1 }.count
        let end = zip(old.dropFirst(start).reversed(), now.dropFirst(start).reversed()).prefix { $0 == $1 }.count
        let removed = old[start..<(old.count - end)], added = now[start..<(now.count - end)]
        guard (1...3).contains(removed.count), (1...3).contains(added.count) else { return nil }
        let wrong = bare(removed.joined(separator: " ")), right = bare(added.joined(separator: " "))
        // Short words such as “a” or “is” are right in most other places; a change of capitals alone isn't a wrong word.
        guard wrong.utf16.count >= 3, !right.isEmpty, lower(wrong) != lower(right), isValid(wrong, right) else { return nil }
        return (wrong, right)
    }

    /// Without capitals, and with every letter in its place: `İ` is the only one that would get longer. Foundation's own
    /// search finds “ß” in “ss”, and in a single “s” with whatever follows it.
    private static func lower(_ text: String) -> [UInt16] {
        let isTurkish = text.utf16.contains(0x130)
        let plain = isTurkish ? String(String.UnicodeScalarView(text.unicodeScalars.map { $0 == "İ" ? "i" : $0 })) : text
        return plain.lowercased().utf16.map { $0 == 0x3c2 ? 0x3c3 : $0 } // Greek has two small sigmas.
    }

    /// The largest size up to `limit` that fits, or 0.
    private static func longest(_ limit: Int, _ fits: (Int) -> Bool) -> Int { stride(from: limit, to: 0, by: -1).first(where: fits) ?? 0 }

    private static func isSame(_ a: Substring, _ b: Substring) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { $0 == $1 || lower(String($0)) == lower(String($1)) }
    }

    private static func starts(_ range: Range<String.Index>, in text: String) -> Bool {
        isEdge(text[range.lowerBound], range.lowerBound == text.startIndex ? nil : text[text.index(before: range.lowerBound)])
    }

    private static func ends(_ range: Range<String.Index>, in text: String) -> Bool {
        isEdge(text[text.index(before: range.upperBound)], range.upperBound == text.endIndex ? nil : text[range.upperBound])
    }

    /// Whether a match may start or end here: next to it is no letter, or the script puts no spaces between words.
    private static func isEdge(_ inside: Character, _ outside: Character?) -> Bool {
        TranscriptText.isUnspaced(inside) || !isWord(inside) || !(outside.map(isWord) ?? false)
    }

    private static func isWord(_ character: Character) -> Bool { character.isLetter || character.isNumber }

    private static func bare(_ words: String) -> String {
        String(words.drop { !isWord($0) }.reversed().drop { !isWord($0) }.reversed())
    }
}
