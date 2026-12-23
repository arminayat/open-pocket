import Foundation

/// Checks for the recordings library the Mac reads from iCloud, with made-up documents only.
@main
enum RecordingsChecks {
    static var count = 0

    static func check(_ passed: Bool, _ what: String) {
        count += 1
        guard passed else { print("FAILED: \(what)"); exit(1) }
    }

    static let sha = String(repeating: "ab", count: 32)

    static func manifest(_ timestamp: String, sha: String = sha) -> RecordingArchive.Manifest {
        let clock = RecordingArchive.wallClock(timestamp)
        let date = "\(clock.prefix(4))-\(clock.dropFirst(4).prefix(2))-\(clock.dropFirst(6).prefix(2))"
        let json = """
        {"schema":1,"id":"\(date)/\(timestamp)","date":"\(date)","timestamp":"\(timestamp)","durationSeconds":60,"bytes":1000,"sha256":"\(sha)"}
        """
        return try! RecordingArchive.parseManifest(Data(json.utf8))
    }

    static func main() {
        setenv("TZ", "Europe/Berlin", 1)
        NSTimeZone.resetSystemTimeZone()
        times()
        titles()
        print("Recordings checks passed (\(count) cases)")
    }

    static func times() {
        check(RecorderClock.string(from: Date(timeIntervalSince1970: 0)) == "19700101000000", "clock is UTC")
        let winter = manifest("20261029134902")
        check(winter.startedAt.timeIntervalSince1970 == 1_793_281_742, "started at 13:49:02 UTC")
        check(winter.startedAt == manifest("PH261029134902").startedAt, "both naming styles give the same moment")
        let calendar = Calendar.current
        check(calendar.component(.hour, from: winter.startedAt) == 14, "winter time is one hour ahead in Berlin")
        check(calendar.component(.hour, from: manifest("20261020134902").startedAt) == 15, "summer time is two hours ahead")

        let snapshot = LibrarySnapshot(recordings: ["20261029233000", "20261029130000", "20261028233000"].enumerated().map {
            LibraryRecording(manifest: manifest($1, sha: String(repeating: "\($0)", count: 64)))
        })
        check(snapshot.days.map { $0.recordings.count } == [1, 2], "late recordings belong to the next local day")
    }

    static func titles() {
        let m = manifest("20261023120000")
        func title(_ folder: String) -> String? { RecordingArchive.folderTitle(folder, manifest: m) }
        check(title("2026-10-23/12.00 – Planning call") == "Planning call", "named in UTC")
        check(title("2026-10-23/14.00 – Planning call") == "Planning call", "named in Berlin")
        check(title("2026-10-24/02.00 – Planning call") == "Planning call", "named in Auckland-like zones, next day")
        check(title("2026-10-23/14.00") == nil, "no title")
        check(title("2026-10-23 12.00 – Earlier layout") == "Earlier layout", "earlier top-level layout")
        check(title("2026-10-23/14.00 (ababab) – Twin") == "Twin", "short checksum of this recording")
        check(title("2026-10-23/14.00 (123456) – Twin") == "14.00 (123456) – Twin", "someone else's checksum isn't ours")
        check(title("2026-10-23/09.07 – Standup") == "09.07 – Standup", "a time no zone gives is a person's own name")
        check(title("2026-10-23_20261023120000-\(sha)") == nil, "oldest checksum names")
        check(title("Salary talk") == "Salary talk", "renamed in Finder")
    }
}
