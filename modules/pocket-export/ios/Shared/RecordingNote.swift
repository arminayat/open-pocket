import CryptoKit
import Foundation

/// One recording as a Markdown note, for Obsidian or any other folder. The iPhone and the Mac app write the same note,
/// so both can export into one vault.
struct RecordingNote: Codable, Equatable {
  struct Line: Codable, Equatable {
    var text: String
    /// Seconds from the start; nil when the app that transcribed it gave no times.
    var start: Double?
    var speaker: Int?
  }

  /// `2026-12-23/20261223130500`
  var id: String
  /// Seconds since 1970.
  var recordedAt: Double
  var seconds: Double
  var title: String?
  /// As the AI wrote it, with its to-dos.
  var summary: String?
  /// The person's own notes, in Markdown.
  var notes: String?
  var lines: [Line]
  var speakers: [String]
  /// The latest change of any part, as ISO 8601 in UTC. An older version never replaces a newer one.
  var updated: String

  static let audioFolder = "Audio"

  /// Opens the recording in Open Pocket.
  static func link(_ id: String) -> String {
    "openpocket://recordings/\(id.replacingOccurrences(of: "/", with: "%2F"))"
  }

  /// Which recording such a link opens. Nil for any other link.
  static func id(in link: String) -> String? {
    let scheme = Self.link("")
    guard link.hasPrefix(scheme), let id = String(link.dropFirst(scheme.count)).removingPercentEncoding, !id.isEmpty else { return nil }
    return id
  }

  // MARK: Names

  /// `2026-12-23 14.05`, in this device's time zone.
  func prefix(zone: TimeZone = .current) -> String { Self.stamp(recordedAt, "yyyy-MM-dd HH.mm", zone) }

  func fileName(zone: TimeZone = .current) -> String {
    let title = Self.cleaned(title ?? "")
    return "\(prefix(zone: zone))\(title.isEmpty ? "" : " \(title)").md"
  }

  /// Named by its time only, so a new title never moves the audio.
  func audioName(zone: TimeZone = .current) -> String { "\(Self.stamp(recordedAt, "yyyy-MM-dd HH.mm.ss", zone)).mp3" }

  /// A title as part of a file name: without what file systems, iCloud or Obsidian links can't hold.
  static func cleaned(_ title: String) -> String {
    let refused = CharacterSet(charactersIn: "/\\:*?\"<>|#^[]").union(.controlCharacters).union(.newlines)
    let words = title.components(separatedBy: refused).joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return String(words.prefix(100)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
  }

  // MARK: Text

  /// The whole file. `audio` is the name of its copy in the `Audio` folder.
  func text(audio: String? = nil, zone: TimeZone = .current) -> String {
    let (body, todos) = SummaryText.split((summary ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
    var parts: [String] = []
    if let audio {
      let path = audio.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? audio
      parts.append("![Recording](\(Self.audioFolder)/\(path))")
    }
    if !body.isEmpty { parts.append(body) }
    if !todos.isEmpty {
      parts.append("## To-dos")
      parts.append(todos.map { "- [ ] \($0.text)\($0.due.map { " 📅 \($0)" } ?? "")" }.joined(separator: "\n"))
    }
    if let notes = notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty { parts += ["## Notes", notes] }
    let transcript = transcriptText()
    if !transcript.isEmpty { parts += ["## Transcript", transcript] }

    var head = [String]()
    if let title, !title.isEmpty { head.append("title: \(Self.quoted(title))") }
    head.append("date: \(Self.stamp(recordedAt, "yyyy-MM-dd'T'HH:mm:ss", zone))")
    head.append("duration: \(Self.quoted(Self.clock(seconds)))")
    let names = speakers.filter { !$0.isEmpty }
    if !names.isEmpty { head.append("speakers: [\(names.map(Self.quoted).joined(separator: ", "))]") }
    head.append("tags: [recording]")
    head.append("recording: \(Self.quoted(Self.link(id)))")
    head.append("updated: \(updated)")
    let rest = "\n---\n\n\(parts.joined(separator: "\n\n"))\n"
    let start = "---\n\(head.joined(separator: "\n"))"
    return "\(start)\n\(Self.checksumKey)\(Self.checksum(start + rest))\(rest)"
  }

  /// A turn per speaker, or a paragraph every few sentences when nobody told the speakers apart.
  private func transcriptText() -> String {
    var paragraphs: [(speaker: Int?, start: Double?, text: String)] = []
    for line in lines {
      let text = Self.escaped(line.text)
      if var last = paragraphs.last, last.speaker == line.speaker, line.speaker != nil || last.text.count + text.count < 600 {
        last.text += " \(text)"
        paragraphs[paragraphs.count - 1] = last
      } else { paragraphs.append((line.speaker, line.start, text)) }
    }
    return paragraphs.map { paragraph in
      let name = paragraph.speaker.map { index in
        "**\(Self.escaped(speakers.indices.contains(index) && !speakers[index].isEmpty ? speakers[index] : "Speaker \(index + 1)"))**"
      }
      let head = [name, paragraph.start.map(Self.clock)].compactMap { $0 }.joined(separator: " · ")
      // Two spaces: a line break in every Markdown app.
      return head.isEmpty ? paragraph.text : "\(head)  \n\(paragraph.text)"
    }.joined(separator: "\n\n")
  }

  // MARK: Reading a note back

  /// Which recording a file is about, and whether anybody changed it since Open Pocket wrote it. Nil for other files.
  static func read(_ text: String) -> (id: String, updated: String, untouched: Bool, audio: String?)? {
    var lines = text.components(separatedBy: "\n")
    guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") else { return nil }
    func value(_ key: String) -> (index: Int, text: String)? {
      lines[1..<end].firstIndex { $0.hasPrefix(key) }.map { ($0, String(lines[$0].dropFirst(key.count)).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))) }
    }
    guard let id = value("recording:").flatMap({ Self.id(in: $0.text) }) else { return nil }
    let updated = value("updated:")?.text ?? ""
    let embed = lines[end...].first { $0.hasPrefix("![Recording](\(audioFolder)/") && $0.hasSuffix(")") }
      .flatMap { String($0.dropFirst("![Recording](\(audioFolder)/".count).dropLast()).removingPercentEncoding }
    guard let sum = value(checksumKey) else { return (id, updated, false, embed) }
    lines.remove(at: sum.index)
    return (id, updated, checksum(lines.joined(separator: "\n")) == sum.text, embed)
  }

  // MARK: Helpers

  private static let checksumKey = "openpocket: "

  private static func checksum(_ text: String) -> String {
    SHA256.hash(data: Data(text.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
  }

  /// `3:07`, or `1:03:07` from an hour on.
  static func clock(_ seconds: Double) -> String {
    let whole = max(0, Int(seconds))
    let (hours, minutes, rest) = (whole / 3600, whole / 60 % 60, whole % 60)
    return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
  }

  private static func stamp(_ seconds: Double, _ format: String, _ zone: TimeZone) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = zone
    formatter.dateFormat = format
    return formatter.string(from: Date(timeIntervalSince1970: seconds))
  }

  private static func quoted(_ text: String) -> String {
    let line = text.components(separatedBy: CharacterSet.newlines.union(.controlCharacters)).joined(separator: " ")
    return "\"\(line.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\""
  }

  /// Spoken words are never Markdown.
  private static func escaped(_ text: String) -> String {
    text.reduce(into: "") { out, character in
      if "\\`*_[]<>#|".contains(character) { out.append("\\") }
      out.append(character)
    }
  }
}
