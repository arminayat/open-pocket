import Foundation

/// A recording the person deleted. The record outlives the recording, so every device, the recorder included, can
/// delete its copy later and none of them brings it back.
struct Deletion: Codable, Equatable {
    /// `2026-12-23/20261223130500`
    let id: String
    let deletedAt: String
    /// Only the audio is deleted; transcript, summary and notes stay.
    let keepText: Bool

    /// Everything any device deleted. Deleting it all wins over keeping the text, whichever came first.
    static func merge(_ known: [String: Deletion], _ found: [Deletion], now: Date = Date()) -> [String: Deletion] {
        var merged = known
        for next in found {
            if let current = merged[next.id] {
                if current.keepText, !next.keepText { merged[next.id] = next }
            } else if let date = DeviceNote.date(next.deletedAt), now.timeIntervalSince(date) < 365 * 86_400 {
                // Older ones have been seen by every device in use.
                merged[next.id] = next
            }
        }
        return merged
    }
}

/// What one device tells the person's others: `devices/<device id>.json`, next to the library and out of sight. Only the
/// device itself writes its file. The same rules as `src/lib/icloud/devices.ts`.
struct DeviceNote: Codable, Equatable {
    var schema = 1
    var name = ""
    /// It transcribes or summarizes new recordings by itself, so the others leave them alone.
    var transcribes = false
    var summarizes = false
    /// It brings new recordings from the recorder into the library by itself, so the others give them a moment to arrive.
    var fetches = false
    /// A Mac that needs the recorder at any time, such as for dictation, so the others let go of it in between.
    var usesPocket = false
    /// Recordings the Pocket made while it was a Mac's microphone or listened for gestures.
    var dictations: [String] = []
    /// Everything this device knows was deleted or corrected, its own and what it learned from others.
    var deletions: [Deletion] = []
    var corrections: [WordCorrection] = []
    var updatedAt = ""

    static let maxIDs = 20_000
    private static let device = try! NSRegularExpression(pattern: "^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$")
    private static let recording = try! NSRegularExpression(pattern: "^[0-9]{4}-[0-9]{2}-[0-9]{2}/[A-Za-z0-9._-]{1,80}$")

    /// A device's name on one line. Cleaning it again changes nothing, or its note would be written over and over.
    static func cleaned(_ name: String) -> String {
        let line = String(String.UnicodeScalarView(name.unicodeScalars.map { RecordingArchive.isControl($0) ? " " : $0 }))
        return String(line.trimmingCharacters(in: .whitespaces).prefix(80)).trimmingCharacters(in: .whitespaces)
    }

    static func isDevice(_ id: String) -> Bool { device.firstMatch(in: id, range: NSRange(id.startIndex..., in: id)) != nil }
    static func isRecording(_ id: String) -> Bool { recording.firstMatch(in: id, range: NSRange(id.startIndex..., in: id)) != nil }
    static func date(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = .withInternetDateTime
        return formatter.date(from: text)
    }

    /// Nil for a file that can't be used. Unknown fields are ignored: a newer app may have written them.
    static func parse(_ data: Data) -> DeviceNote? {
        guard let value = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], value["schema"] as? Int == 1,
              let updatedAt = value["updatedAt"] as? String, date(updatedAt) != nil else { return nil }
        let list = { (key: String) in value[key] as? [[String: Any]] ?? [] }
        return DeviceNote(
            name: cleaned(value["name"] as? String ?? ""),
            transcribes: value["transcribes"] as? Bool ?? false, summarizes: value["summarizes"] as? Bool ?? false,
            fetches: value["fetches"] as? Bool ?? false, usesPocket: value["usesPocket"] as? Bool ?? false,
            dictations: (value["dictations"] as? [Any] ?? []).compactMap { $0 as? String }.filter { $0.utf16.count <= 200 }.suffix(maxIDs),
            deletions: list("deletions").compactMap {
                guard let id = $0["id"] as? String, isRecording(id), let at = $0["deletedAt"] as? String, date(at) != nil else { return nil }
                return Deletion(id: id, deletedAt: at, keepText: $0["keepText"] as? Bool ?? false)
            },
            corrections: list("corrections").compactMap {
                guard let wrong = $0["wrong"] as? String, let at = $0["updatedAt"] as? String, date(at) != nil,
                      $0["right"] is NSNull || $0["right"] is String else { return nil }
                let right = $0["right"] as? String
                return WordCorrections.isValid(wrong, right ?? "") ? WordCorrection(wrong: wrong, right: right, updatedAt: at) : nil
            },
            updatedAt: updatedAt)
    }

    /// Apps only learn an iPhone's name as "iPhone".
    var called: String { ["", "iPhone"].contains(name) ? "your iPhone" : name }

    var data: Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try? encoder.encode(self)
    }

    /// Whether this device's file has to be written: something changed, or the last sign of life is getting old.
    func differs(from stored: DeviceNote?, now: Date = Date()) -> Bool {
        guard let stored, let written = Self.date(stored.updatedAt) else { return true }
        return content != stored.content || ((transcribes || summarizes || fetches || usesPocket) && now.timeIntervalSince(written) > 3 * 86_400)
    }

    /// What it says, whenever it was written and in whatever order.
    var content: DeviceNote {
        var note = self
        note.updatedAt = ""
        note.deletions.sort { $0.id < $1.id }
        note.corrections.sort { $0.wrong < $1.wrong }
        return note
    }

    /// Another device that does something by itself, if one does. A device that was silent for three weeks doesn't count.
    static func other(_ job: KeyPath<DeviceNote, Bool>, in notes: [String: DeviceNote], but own: String, now: Date = Date()) -> DeviceNote? {
        notes.filter { id, note in id != own && note[keyPath: job] && (date(note.updatedAt).map { now.timeIntervalSince($0) < 21 * 86_400 } ?? false) }
            .values.max { $0.updatedAt < $1.updatedAt }
    }
}
