import Foundation

/// The to-dos at the end of an AI summary. The same rules as `src/lib/ai/todos.ts`.
enum SummaryText {
  struct Todo: Equatable {
    var text: String
    /// `YYYY-MM-DD`
    var due: String?
  }

  /// `To-dos:` as Open Pocket asks for it; `Action items:` in summaries written before.
  private static let heading = regex("^[#*\\s]*(?:to-?dos?|action items)[*\\s]*:?[*\\s]*$")
  private static let item = regex("^\\s*[-*•]\\s+(?:\\[[ x]?\\]\\s*)?(.+)$")
  private static let date = regex("\\s*\\[(\\d{4}-\\d{2}-\\d{2})\\]\\s*\\.?$")

  static func split(_ summary: String) -> (body: String, todos: [Todo]) {
    let lines = summary.components(separatedBy: "\n")
    guard let start = lines.lastIndex(where: { heading.firstMatch(in: $0, range: whole($0)) != nil }) else { return (summary, []) }
    var todos: [Todo] = []
    var end = start + 1
    while end < lines.count {
      let line = lines[end]
      if line.trimmingCharacters(in: .whitespaces).isEmpty { end += 1; continue }
      guard let match = item.firstMatch(in: line, range: whole(line)), let range = Range(match.range(at: 1), in: line) else { break }
      var text = String(line[range])
      var due: String?
      if let found = date.firstMatch(in: text, range: whole(text)), let day = Range(found.range(at: 1), in: text), let all = Range(found.range, in: text) {
        due = isDate(String(text[day])) ? String(text[day]) : nil
        text = String(text[..<all.lowerBound])
      }
      todos.append(Todo(text: text.trimmingCharacters(in: .whitespaces), due: due))
      end += 1
    }
    guard !todos.isEmpty else { return (summary, []) }
    let body = (lines[..<start] + lines[end...]).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    return (body, todos.filter { !$0.text.isEmpty })
  }

  static func components(_ day: String) -> DateComponents? {
    let parts = day.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3 else { return nil }
    let value = DateComponents(calendar: Calendar(identifier: .gregorian), year: parts[0], month: parts[1], day: parts[2])
    return value.isValidDate ? value : nil
  }

  private static func isDate(_ day: String) -> Bool { components(day) != nil }
  private static func whole(_ text: String) -> NSRange { NSRange(text.startIndex..., in: text) }
  private static func regex(_ pattern: String) -> NSRegularExpression {
    // swiftlint:disable:next force_try
    try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
  }
}
