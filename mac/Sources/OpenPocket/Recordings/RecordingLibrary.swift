import Foundation

/// One file a scan found, by its path under `Documents/`.
struct ArchiveFile: Equatable {
    let path: String
    var downloaded: Bool
    var conflict: Bool
    /// Size and modification time, so unchanged documents aren't read again.
    var stamp: String = ""
    var modified: Date?
}

/// What reading one small document gave.
enum ArchiveRead { case data(Data), pending, failed }

/// A recording as the Mac shows it: everything every folder holding the same audio checksum has.
struct LibraryRecording: Identifiable, Equatable {
    var id: String { manifest.sha256 }
    let manifest: RecordingArchive.Manifest
    /// Where it is under `Documents/`; more than one after two devices saved it at the same time.
    var folders: [String] = []
    var folderTitle: String?
    var summary: RecordingArchive.Artifact?
    var transcript: RecordingArchive.Artifact?
    var note: RecordingArchive.Artifact?
    /// `…/audio.mp3` under `Documents/`, from the first folder that has one.
    var audioPath: String?
    /// When it was put into the library, and when its transcript was.
    var savedAt: Date?
    var transcribedAt: Date?

    /// The AI summary's title or the folder's.
    var givenTitle: String? { summary?.title ?? folderTitle }
    /// Without a title, the first words tell recordings apart better than a time does.
    var title: String { givenTitle ?? spoken.map { "“\($0.opening(60))”" } ?? manifest.time }

    /// `16s`, `1m 8s` or `2h 5m`, like the iPhone.
    var duration: String {
        let s = Int(manifest.durationSeconds.rounded())
        return s < 60 ? "\(s)s" : s < 3600 ? "\(s / 60)m \(s % 60)s" : "\(s / 3600)h \(s / 60 % 60)m"
    }

    /// The day it started, in this Mac's time zone.
    var day: Date { Calendar.current.startOfDay(for: manifest.startedAt) }

    /// What was said, if anything was.
    var spoken: String? { transcript?.text.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty }
    var written: String? { note?.text.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty }
    var hasText: Bool { summary != nil || spoken != nil || written != nil }

    /// When a first transcript counts as made: when the recording started, however late it is written. Another device may
    /// have one that hasn't arrived yet, perhaps corrected by hand, and that one has to win. One the person asked for counts
    /// a second more. One that Hex made by itself counts a second less, so that the one the iPhone paid for, often with
    /// speakers, wins (`firstVersionAt` in `src/lib/transcription/state.ts`).
    func firstVersion(isAsked: Bool) -> Date { min(manifest.startedAt, Date()).addingTimeInterval(isAsked ? 1 : -1) }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }

    /// The first words of the first line, cut between two of them.
    func opening(_ limit: Int) -> String {
        let line = prefix { $0 != "\n" }
        guard line.count > limit else { return String(line) }
        let cut = line.prefix(limit)
        return cut[..<(cut.lastIndex(of: " ") ?? cut.endIndex)] + "…"
    }
}

/// Recordings kept out of the way, by the same rules as on the iPhone (`src/lib/pocket/clutter.ts`).
enum Clutter {
    /// An accidental press, or what the Pocket recorded while it was this or another Mac's microphone.
    static func isThrowaway(id: String, seconds: Double, dictations: Set<String>) -> Bool {
        seconds < 4 || (seconds < 5 * 60 && dictations.contains(id))
    }

    /// Throwaway ones, and ones whose finished transcript has no words. Never one with a summary, notes or words.
    static func contains(_ r: LibraryRecording, dictations: Set<String>) -> Bool {
        guard !r.hasText else { return false }
        return isThrowaway(id: r.manifest.id, seconds: r.manifest.durationSeconds, dictations: dictations)
            || (r.transcript != nil && r.manifest.durationSeconds < 10 * 60)
    }
}

struct LibrarySnapshot: Equatable {
    /// An earlier version of a transcript, and the document that replaced it. `since`: when the later of the two was
    /// written, since a first transcript carries the recording's start instead of that time.
    struct Replaced: Equatable {
        let path: String
        let by: String
        let since: Date
    }

    /// Newest first.
    var recordings: [LibraryRecording] = []
    /// Documents iCloud hasn't downloaded to this Mac yet.
    var pending = 0
    /// Recordings of which nothing but their folder is known yet.
    var unknown = 0
    /// Invalid or conflicting documents, skipped.
    var unreadable = 0
    var replaced: [Replaced] = []

    var days: [(date: Date, recordings: [LibraryRecording])] { Self.days(of: recordings) }

    /// Recordings grouped by day, newest day first.
    static func days(of recordings: [LibraryRecording]) -> [(date: Date, recordings: [LibraryRecording])] {
        var out: [(date: Date, recordings: [LibraryRecording])] = []
        for r in recordings {
            if out.last?.date == r.day { out[out.count - 1].recordings.append(r) }
            else { out.append((r.day, [r])) }
        }
        return out
    }
}

/// Documents read before. Their names are checksums of what is in them, so a name never means anything else.
final class ArtifactCache {
    fileprivate var artifacts: [String: RecordingArchive.Artifact] = [:]
}

enum LibraryBuilder {
    /// Reads every folder's `recording.json`, groups folders by audio checksum, and keeps each kind's newest
    /// text document across them, as the iPhone's sync does when it imports.
    static func build(files: [ArchiveFile], cache: ArtifactCache = ArtifactCache(), read: (ArchiveFile) -> ArchiveRead) -> LibrarySnapshot {
        var snapshot = LibrarySnapshot()
        var byPath: [String: ArchiveFile] = [:]
        var leaves: [String: [String]] = [:]
        for file in files {
            guard let part = RecordingArchive.archivePath(file.path), byPath[file.path] == nil else { continue }
            byPath[file.path] = file
            leaves[part.folder, default: []].append(part.leaf)
        }

        var manifests: [String: RecordingArchive.Manifest] = [:]
        var foldersBySha: [String: [String]] = [:]
        for (folder, names) in leaves where names.contains("recording.json") {
            let file = byPath["\(folder)/recording.json"]!
            if file.conflict { snapshot.unreadable += 1; continue }
            switch read(file) {
            case .pending: snapshot.pending += 1; snapshot.unknown += 1
            case .failed: snapshot.unreadable += 1
            case .data(let data):
                guard let manifest = try? RecordingArchive.parseManifest(data) else { snapshot.unreadable += 1; continue }
                manifests[folder] = manifest
                foldersBySha[manifest.sha256, default: []].append(folder)
            }
        }

        var seen: [String: RecordingArchive.Artifact] = [:]
        for folders in foldersBySha.values.map({ $0.sorted() }) {
            let manifest = manifests[folders[0]]!
            var recording = LibraryRecording(manifest: manifest, folders: folders)
            var latest: [RecordingArchive.Kind: (artifact: RecordingArchive.Artifact, path: String)] = [:]
            var older: [(artifact: RecordingArchive.Artifact, path: String)] = []
            for folder in folders {
                for leaf in leaves[folder, default: []].sorted() where RecordingArchive.isTextDocument(leaf) {
                    let path = "\(folder)/\(leaf)", file = byPath[path]!
                    if file.conflict { snapshot.unreadable += 1; continue }
                    var found = cache.artifacts[leaf]
                    if found == nil {
                        switch read(file) {
                        case .pending: snapshot.pending += 1; continue
                        case .failed: snapshot.unreadable += 1; continue
                        case .data(let data): found = try? RecordingArchive.parseArtifact(data, leaf: leaf)
                        }
                    }
                    guard let artifact = found else { snapshot.unreadable += 1; continue }
                    seen[leaf] = artifact
                    if let current = latest[artifact.kind.family] {
                        guard RecordingArchive.isNewer(artifact, than: current.artifact) else { older.append((artifact, path)); continue }
                        older.append(current)
                    }
                    latest[artifact.kind.family] = (artifact, path)
                }
            }
            for (artifact, path) in older where artifact.kind.family == .transcript {
                // The same version with and without times belongs together.
                guard let newest = latest[.transcript], newest.artifact.updatedAt != artifact.updatedAt else { continue }
                let written = [RecordingArchive.date(newest.artifact.updatedAt), byPath[newest.path]?.modified ?? Date(), byPath[path]?.modified]
                snapshot.replaced.append(.init(path: path, by: newest.path, since: written.compactMap { $0 }.max() ?? Date()))
            }
            recording.summary = latest[.summary]?.artifact
            recording.transcript = latest[.transcript]?.artifact
            recording.note = latest[.note]?.artifact
            recording.folderTitle = folders.lazy.compactMap { RecordingArchive.folderTitle($0, manifest: manifest) }.first
            recording.audioPath = folders.lazy.map { "\($0)/audio.mp3" }
                .first { byPath[$0] != nil && byPath[$0]?.conflict == false }
            recording.savedAt = folders.compactMap { byPath["\($0)/recording.json"]?.modified }.min()
            recording.transcribedAt = latest[.transcript].flatMap { byPath[$0.path]?.modified }
            snapshot.recordings.append(recording)
        }
        cache.artifacts = seen
        snapshot.recordings.sort { ($0.manifest.clock, $0.id) > ($1.manifest.clock, $1.id) }
        snapshot.replaced.sort { $0.path < $1.path }
        return snapshot
    }

    /// `OpenPocket --recordings-test <folder>`: reads a folder laid out like the iCloud container's
    /// `Documents/` and prints counts only, never names or text.
    static func offlineCheck(folder: URL) -> String {
        let archive = ArchiveFolder(root: folder)
        let files = archive.list()
        let s = build(files: files, read: archive.read)
        let count = { (has: (LibraryRecording) -> Bool) in s.recordings.filter(has).count }
        return [
            "files \(files.count)",
            "recordings \(s.recordings.count)",
            "days \(s.days.count)",
            "summaries \(count { $0.summary != nil })",
            "transcripts \(count { $0.transcript != nil })",
            "notes \(count { $0.note != nil })",
            "audio \(count { $0.audioPath != nil })",
            "folder titles \(count { $0.summary == nil && $0.folderTitle != nil })",
            "pending \(s.pending)",
            "unreadable \(s.unreadable)",
        ].joined(separator: ", ")
    }
}
