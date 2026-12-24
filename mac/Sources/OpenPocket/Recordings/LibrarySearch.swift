import Foundation

/// Finds recordings by what was said, written or named, like the search in Open Pocket on iPhone (`src/lib/search.ts`).
final class LibrarySearch {
    /// Where a search found something, the most telling place first.
    enum Place: Int, CaseIterable { case title, speakers, summary, notes, transcript }

    struct Item {
        let id: String
        var texts: [Place: String]
    }
    struct Hit: Equatable {
        let id: String
        let place: Place
        let text: String
    }
    struct Excerpt: Equatable {
        var before: String
        var match: String
        var after: String
        /// Position among the text's lines; in a transcript the line that was spoken.
        var line: Int
    }

    /// Folded texts, so every further letter of a search is quick.
    private var known: [String: (text: String, folded: [UInt8])] = [:]

    /// Without capitals and accents, so “uber” finds “Über”.
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "ß", with: "ss")
    }

    static func words(_ query: String) -> [String] {
        var seen = Set<String>()
        return fold(query).split(whereSeparator: \.isWhitespace).map(String.init).filter { seen.insert($0).inserted }
    }

    /// The recordings that have every word somewhere, though not all in the same place. Items come newest first.
    func hits(_ query: String, in items: [Item]) -> [Hit] {
        let words = Self.words(query).map { Array($0.utf8) }
        guard !words.isEmpty else { return [] }
        var used: [String: (text: String, folded: [UInt8])] = [:]
        var found: [Hit] = []
        for item in items {
            var missing = Set(words.indices), best: (hit: Hit, count: Int)?
            for place in Place.allCases {
                guard let text = item.texts[place], !text.isEmpty else { continue }
                let key = "\(place.rawValue) \(item.id)"
                let entry: (text: String, folded: [UInt8])
                if let last = known[key], last.text == text { entry = last } else { entry = (text, Array(Self.fold(text).utf8)) }
                used[key] = entry
                let present = words.indices.filter { Self.place(of: words[$0], in: entry.folded) != nil }
                missing.subtract(present)
                if present.count > best?.count ?? 0 { best = (Hit(id: item.id, place: place, text: text), present.count) }
            }
            if let best, missing.isEmpty { found.append(best.hit) }
        }
        known = used
        return Place.allCases.flatMap { place in found.filter { $0.place == place } }
    }

    private static func place(of word: [UInt8], in text: [UInt8]) -> Int? {
        text.withUnsafeBytes { hay in
            word.withUnsafeBytes { needle in
                memmem(hay.baseAddress, hay.count, needle.baseAddress, needle.count).map { UnsafeRawPointer($0) - hay.baseAddress! }
            }
        }
    }

    /// The line that has the most of the searched words, cut around the first of them.
    static func excerpt(_ text: String, _ query: String) -> Excerpt? {
        let words = words(query).map { Array($0.utf8) }
        var best: (line: Int, text: String, folded: [UInt8], count: Int)?
        for (index, line) in text.components(separatedBy: "\n").enumerated() {
            let folded = Array(fold(line).utf8)
            let count = words.filter { place(of: $0, in: folded) != nil }.count
            if count > best?.count ?? 0 { best = (index, line, folded, count) }
        }
        guard let best, let word = words.first(where: { place(of: $0, in: best.folded) != nil }), let at = place(of: word, in: best.folded) else { return nil }
        // Folding can change lengths, so both ends are found letter by letter. A letter without its marks finds the whole one.
        let line = best.text
        func size(_ index: String.Index) -> Int { fold(String(line[index])).utf8.count }
        var start = line.startIndex, length = 0
        while start < line.endIndex, length + size(start) <= at { length += size(start); start = line.index(after: start) }
        var end = start
        while end < line.endIndex, length < at + word.count { length += size(end); end = line.index(after: end) }
        var from = line.index(start, offsetBy: -36, limitedBy: line.startIndex) ?? line.startIndex
        let isCut = from > line.startIndex
        if isCut, let space = line[from..<start].firstIndex(of: " ") { from = line.index(after: space) }
        let before = isCut ? "…" + line[from..<start]
            : line[from..<start].replacingOccurrences(of: "^(?:#+\\s+|\\s*-\\s+)", with: "", options: .regularExpression)
        return Excerpt(before: before, match: String(line[start..<end]), after: String(line[end...].prefix(120)), line: best.line)
    }
}
