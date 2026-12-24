import Foundation

/// What the recorder and an app say to each other. Pocket Libre protocol, MIT, shahcolate; see THIRD_PARTY_NOTICES.md.
/// Shared by Open Pocket for iPhone and for Mac; the same rules as `src/lib/pocket/protocol.ts`.
enum PocketWire {
  struct Channels: Equatable {
    let service: String
    /// Where commands go, the preferred one first: the vendor app writes to A2 with a response, A3 also works.
    let write: [String]
    let replies: String
    let audioService: String
    let audio: String
  }
  static let current = Channels(service: "001120A0-2233-4455-6677-889912345678",
                                write: ["001120A2-2233-4455-6677-889912345678", "001120A3-2233-4455-6677-889912345678"],
                                replies: "001120A3-2233-4455-6677-889912345678",
                                audioService: "001120A0-2233-4455-6677-889912345678",
                                audio: "001120A1-2233-4455-6677-889912345678")
  static let legacy = Channels(service: "E49A3001-F69A-11E8-8EB2-F2801F1B9FD1",
                               write: ["E49A3002-F69A-11E8-8EB2-F2801F1B9FD1"],
                               replies: "E49A3003-F69A-11E8-8EB2-F2801F1B9FD1",
                               audioService: "E49A25F8-F69A-11E8-8EB2-F2801F1B9FD1",
                               audio: "E49A28E1-F69A-11E8-8EB2-F2801F1B9FD1")

  static func command(_ text: String) -> Data { Data("APP&\(text)".utf8) }

  /// The recorder's key: 16 printable characters, none of them an ampersand.
  static func isKey(_ text: String) -> Bool {
    text.utf8.count == 16 && text.utf8.allSatisfy { (0x21...0x7e).contains($0) && $0 != 0x26 }
  }

  /// The time as the recorder keeps it: UTC, `yyyyMMddHHmmss`. Recordings are named by it.
  static func clock(_ date: Date) -> String { format("yyyyMMddHHmmss").string(from: date) }
  /// When a recording started, from its name: `20261223130500`, on some firmware `PH261223130500`.
  static func start(of stamp: String) -> Date? {
    if stamp.count == 14, number(stamp) != nil { return format("yyyyMMddHHmmss").date(from: stamp) }
    return stamp.count == 14 && stamp.hasPrefix("PH") ? format("yyyyMMddHHmmss").date(from: "20" + stamp.dropFirst(2)) : nil
  }
  private static func format(_ pattern: String) -> DateFormatter {
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.timeZone = TimeZone(identifier: "UTC")
    format.dateFormat = pattern
    return format
  }

  static func number(_ text: String) -> Int? {
    !text.isEmpty && text.utf8.allSatisfy { (0x30...0x39).contains($0) } ? Int(text) : nil
  }
  static func isDay(_ text: String) -> Bool {
    let parts = text.split(separator: "-", omittingEmptySubsequences: false)
    return parts.map(\.count) == [4, 2, 2] && parts.allSatisfy { number(String($0)) != nil }
  }
  /// Names become file names and commands, so nothing else is accepted.
  static func isName(_ text: String) -> Bool {
    !text.isEmpty && text.utf8.count <= 128 && text != "." && text != ".." && text.utf8.allSatisfy {
      (0x30...0x39).contains($0) || (0x41...0x5a).contains($0) || (0x61...0x7a).contains($0) || [0x2d, 0x2e, 0x5f].contains($0)
    }
  }
}

/// One `MCU&NAME&value` message.
struct PocketReply: Equatable {
  let name: String
  let value: String

  init?(_ text: String) {
    let clean = text.replacingOccurrences(of: "\0", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard clean.hasPrefix("MCU&") else { return nil }
    let parts = clean.dropFirst(4).split(separator: "&", maxSplits: 1, omittingEmptySubsequences: false)
    guard let name = parts.first, !name.isEmpty, name.utf8.allSatisfy({ (0x41...0x5a).contains($0) || $0 == 0x5f }) else { return nil }
    self.name = String(name)
    value = parts.count > 1 ? String(parts[1]) : ""
  }

  var fields: [String] { value.split(separator: "&", omittingEmptySubsequences: false).map(String.init) }
}

/// Finds the messages in what arrives. Notifications may join several or split one, and nothing marks an end, so the last
/// one counts as complete after a moment of quiet (`flush`).
struct ReplyDecoder {
  private var buffer = ""
  private static let fields = ["SK": 1, "BAT": 1, "FW": 1, "WF": 1, "T": 1, "REC": 1, "STE": 1, "U": 1, "F": 3, "DIRS": 1, "DIRS_SUM": 1, "LIST": 1]

  mutating func feed(_ data: Data) -> [PocketReply] {
    buffer += String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\0", with: "")
    if buffer.utf8.count > 8192 { buffer = "" }
    var replies: [PocketReply] = []
    guard let first = buffer.range(of: "MCU&") else { return [] }
    buffer.removeSubrange(..<first.lowerBound)
    while let next = buffer.range(of: "MCU&", range: buffer.index(buffer.startIndex, offsetBy: 4)..<buffer.endIndex) {
      if let reply = PocketReply(String(buffer[..<next.lowerBound])) { replies.append(reply) }
      buffer.removeSubrange(..<next.lowerBound)
    }
    return replies
  }

  mutating func flush() -> PocketReply? {
    guard let reply = PocketReply(buffer) else { return nil }
    // An unfinished message waits for its rest.
    if let least = Self.fields[reply.name] {
      let known = reply.fields
      guard known.count >= least, known.prefix(least).allSatisfy({ !$0.isEmpty }) else { return nil }
    }
    buffer = ""
    return reply
  }
}

/// A recording as the recorder lists it. `id` is the same as in the apps' libraries.
struct RecorderFile: Hashable, Codable, Sendable {
  let date: String
  let stamp: String
  let seconds: Int
  var id: String { "\(date)/\(stamp)" }

  init(date: String, stamp: String, seconds: Int) { self.date = date; self.stamp = stamp; self.seconds = seconds }
  /// From `<date>&<name>&<seconds>`.
  init?(_ value: String, date expected: String) {
    let parts = value.split(separator: "&", omittingEmptySubsequences: false).map(String.init)
    guard parts.count == 3, parts[0] == expected, PocketWire.isName(parts[1]), let seconds = PocketWire.number(parts[2]) else { return nil }
    self.init(date: parts[0], stamp: parts[1], seconds: seconds)
  }
  init?(id: String) {
    let parts = id.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    guard parts.count == 2, PocketWire.isDay(parts[0]), PocketWire.isName(parts[1]) else { return nil }
    self.init(date: parts[0], stamp: parts[1], seconds: 0)
  }
}

/// Firmware 1.8.9 sends the notification that closes each 4096-byte block twice and counts both copies in the size it
/// announces (pocket-libre #42). Kept, the copies click about once a second.
struct BlockRepeatFilter {
  private(set) var kept = 0
  private var previous: Data?

  mutating func accept(_ data: Data) -> Bool {
    let before = previous
    previous = nil
    if let before, kept % 4096 == 0, before == data { return false }
    kept += data.count
    if kept % 4096 == 0 { previous = data }
    return true
  }
}

struct PocketFault: LocalizedError, Equatable {
  enum Kind: String { case rejected, silent, disconnected, unavailable, busy, recording, listing, transfer, storage, kept, cancelled }
  let kind: Kind
  let message: String
  var errorDescription: String? { message }

  static let rejected = PocketFault(kind: .rejected, message: "Pocket rejected this key.")
  static let silent = PocketFault(kind: .silent, message: "Pocket isn’t answering. Keep it close and try again.")
  static let disconnected = PocketFault(kind: .disconnected, message: "The connection to Pocket was lost.")
  static let unavailable = PocketFault(kind: .unavailable, message: "Allow Bluetooth for Open Pocket in Settings, then connect your Pocket in the app.")
  static let busy = PocketFault(kind: .busy, message: "Pocket is busy with something else.")
  static let recording = PocketFault(kind: .recording, message: "Pocket is recording.")
  static let listing = PocketFault(kind: .listing, message: "Pocket’s list of recordings was incomplete.")
  static let transfer = PocketFault(kind: .transfer, message: "The recording didn’t arrive completely.")
  static let storage = PocketFault(kind: .storage, message: "The recording could not be saved. Check the available storage.")
  static let kept = PocketFault(kind: .kept, message: "Pocket kept the recording.")
  static let cancelled = PocketFault(kind: .cancelled, message: "Cancelled.")
}
