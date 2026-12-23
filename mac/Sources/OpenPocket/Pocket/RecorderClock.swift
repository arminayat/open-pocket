import Foundation

/// The recorder's own clock, `YYYYMMDDHHMMSS` in UTC. Apps set it on every connection, and it names each recording.
enum RecorderClock {
    static func string(from date: Date) -> String { formatter.string(from: date) }
    static func date(from text: String) -> Date? { formatter.date(from: text) }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMddHHmmss"
        f.isLenient = false
        return f
    }()
}
