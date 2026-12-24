import Foundation

/// Looks through the library while the person types, away from the main thread.
final class RecordingSearch: ObservableObject {
    struct Result: Identifiable, Equatable {
        let id: String
        let place: LibrarySearch.Place
        let excerpt: LibrarySearch.Excerpt?
    }

    @Published var query = ""
    /// Nil while nothing is searched for.
    @Published private(set) var results: [Result]?
    private let search = LibrarySearch()
    private let queue = DispatchQueue(label: "recordings.search", qos: .userInitiated)
    private var version = 0

    func look(in recordings: [LibraryRecording]) {
        version += 1
        let (asked, query) = (version, query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !LibrarySearch.words(query).isEmpty else {
            if results != nil { results = nil }
            return
        }
        queue.async { [weak self] in
            // Another letter was typed meanwhile.
            guard let self, self.isCurrent(asked) else { return }
            let found = self.search.hits(query, in: recordings.map(Self.item))
                .map { Result(id: $0.id, place: $0.place, excerpt: LibrarySearch.excerpt($0.text, query)) }
            DispatchQueue.main.async { if asked == self.version { self.results = found } }
        }
    }

    private func isCurrent(_ asked: Int) -> Bool { DispatchQueue.main.sync { asked == version } }

    static func item(_ r: LibraryRecording) -> LibrarySearch.Item {
        var texts: [LibrarySearch.Place: String] = [:]
        texts[.title] = r.givenTitle
        texts[.speakers] = r.transcript?.speakers.filter { !$0.isEmpty }.joined(separator: "\n")
        texts[.summary] = r.summary.map {
            let (body, todos) = SummaryText.split($0.text)
            return SummaryText.plain(([body] + todos.map(\.text)).joined(separator: "\n"))
        }
        texts[.notes] = r.written.map(SummaryText.plain)
        texts[.transcript] = r.spoken == nil ? nil : r.transcript?.transcript.lines.map(\.text).joined(separator: "\n")
        return .init(id: r.id, texts: texts)
    }

    /// Sample state for `--snapshot` renders.
    func applyPreview(query: String, in recordings: [LibraryRecording]) {
        self.query = query
        results = query.isEmpty ? nil
            : search.hits(query, in: recordings.map(Self.item)).map { .init(id: $0.id, place: $0.place, excerpt: LibrarySearch.excerpt($0.text, query)) }
    }
}
