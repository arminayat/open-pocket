import Foundation

/// Adds to the library folder and deletes from it, by the same rules as Open Pocket on iPhone (`src/lib/icloud/engine.ts`):
/// no file is ever overwritten, a folder belongs to the recording its `recording.json` describes, and only files Open Pocket
/// writes are deleted. Use from the queue that scans.
struct LibraryWriter {
    /// The recording's folder has another name now, because the iPhone gave it one. A new scan finds it.
    struct Moved: LocalizedError { var errorDescription: String? { "The recording isn’t in the library any more." } }

    /// `Documents/`
    let root: URL
    /// What a document said when it was last read, for one that iCloud has moved off this Mac since.
    private let known: (String) -> Data?
    private var files: FileManager { .default }

    init(root: URL, known: @escaping (String) -> Data? = { _ in nil }) {
        self.root = root.standardizedFileURL.resolvingSymlinksInPath()
        self.known = known
    }

    // MARK: Adding

    /// Saves a recording that isn't in the library yet, the audio first: a folder with `recording.json` is always complete.
    /// The audio file is moved. Returns the folder.
    @discardableResult
    func add(_ audio: URL, _ manifest: RecordingArchive.Manifest) throws -> String {
        let document = try RecordingArchive.manifestDocument(manifest)
        try coordinate(root, .forMerging) { try files.createDirectory(at: $0, withIntermediateDirectories: true) }
        let staging = try ICloudPolicy.staging(near: root)
        defer { try? files.removeItem(at: staging) }
        // On the library's own volume, so the last step is one move.
        let prepared = staging.appendingPathComponent("audio.mp3")
        try files.moveItem(at: audio, to: prepared)
        for folder in [RecordingArchive.folderName(manifest), RecordingArchive.folderName(manifest, disambiguate: true)] {
            // Another recording began in the same minute, or the folder can't be read yet.
            guard [.nobody, .recording(manifest.sha256)].contains(owner(of: folder)) else { continue }
            do {
                try publish(prepared, at: "\(folder)/audio.mp3") { existing in
                    try ICloudPolicy.stream(existing, bytes: Int64(manifest.bytes)) == manifest.sha256
                }
                try put(document, in: folder)
            } catch ICloudError.conflict { continue } catch ICloudError.integrity { continue }
            return folder
        }
        throw ICloudError.conflict
    }

    /// Adds documents to a recording that is in the library. Returns the folder they are in.
    @discardableResult
    func put(_ documents: [RecordingArchive.Document], for sha256: String, in folders: [String]) throws -> String {
        let folder = try folder(of: sha256, in: folders, within: 10)
        for document in documents { try put(document, in: folder) }
        return folder
    }

    private func put(_ document: RecordingArchive.Document, in folder: String) throws {
        let staging = try ICloudPolicy.staging(near: root)
        defer { try? files.removeItem(at: staging) }
        let prepared = staging.appendingPathComponent("document")
        try document.data.write(to: prepared)
        try publish(prepared, at: "\(folder)/\(document.leaf)") { try ICloudPolicy.readText($0) == document.data }
    }

    /// Moves a finished file to its place in one step. A file that is there already must be the same one.
    private func publish(_ prepared: URL, at path: String, same: (URL) throws -> Bool) throws {
        let target = root.appendingPathComponent(try ICloudPolicy.path(path))
        try coordinate(target.deletingLastPathComponent(), .forMerging) { folder in
            try ICloudPolicy.safe(folder, within: root)
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try coordinate(target, .forMerging) { target in
            try ICloudPolicy.safe(target, within: root)
            guard files.fileExists(atPath: target.path) || files.isUbiquitousItem(at: target) else {
                return try ICloudPolicy.publish(prepared, to: target)
            }
            guard ArchiveFolder.isDownloaded(target), try same(target) else { throw ICloudError.conflict }
        }
    }

    // MARK: Whose folder it is

    private enum Owner: Equatable {
        case nobody, recording(String)
        /// Its `recording.json` can't be read, or only iCloud has it and was asked for it.
        case unreadable, pending
    }

    private func owner(of folder: String) -> Owner {
        let path = "\(folder)/recording.json", file = root.appendingPathComponent(path)
        guard files.fileExists(atPath: file.path) || files.isUbiquitousItem(at: file) else { return .nobody }
        let isHere = ArchiveFolder.isDownloaded(file)
        guard let data = isHere ? try? ICloudPolicy.readText(file) : known(path) else {
            if !isHere { try? files.startDownloadingUbiquitousItem(at: file) }
            return isHere ? .unreadable : .pending
        }
        return (try? RecordingArchive.parseManifest(data)).map { .recording($0.sha256) } ?? .unreadable
    }

    /// The one of these folders that holds the recording. What only iCloud has gets some seconds to arrive.
    private func folder(of sha256: String, in folders: [String], within seconds: Double) throws -> String {
        let deadline = Date().addingTimeInterval(seconds)
        while true {
            let owners = folders.map(owner)
            if let index = owners.firstIndex(of: .recording(sha256)) { return folders[index] }
            guard owners.contains(.pending) else { throw owners.contains(.unreadable) ? ICloudError.file : Moved() }
            guard Date() < deadline else { throw ICloudError.pending }
            Thread.sleep(forTimeInterval: 0.2)
        }
    }

    // MARK: Deleting

    /// Deletes a recording's own files, or only its audio. Its folder goes too, unless a person put something else in it.
    func remove(_ sha256: String, in folder: String, keepText: Bool) throws {
        _ = try self.folder(of: sha256, in: [folder], within: 0)
        let source = root.appendingPathComponent(try ICloudPolicy.folder(folder), isDirectory: true)
        try coordinate(source, keepText ? [] : .forDeleting) { target in
            try ICloudPolicy.safe(target, within: root)
            try ICloudPolicy.deleteFiles(in: target, folder: folder, keepText: keepText)
            if !keepText { ICloudPolicy.removeEmpty(target.deletingLastPathComponent(), unless: root) }
        }
    }

    /// Deletes one version of a transcript that was replaced, with its copy for reading.
    func removeTranscript(_ path: String) throws {
        for name in [path, path.dropLast(4) + "txt"] {
            let file = root.appendingPathComponent(try ICloudPolicy.transcript(name))
            guard files.fileExists(atPath: file.path) || files.isUbiquitousItem(at: file) else { continue }
            try coordinate(file, .forDeleting) { target in
                try ICloudPolicy.safe(target, within: root)
                try files.removeItem(at: target)
            }
        }
    }

    /// Whether other devices can get this file already. Always true outside iCloud.
    func isUploaded(_ path: String) -> Bool {
        let values = try? root.appendingPathComponent(path).resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemIsUploadedKey])
        return values?.isUbiquitousItem != true || values?.ubiquitousItemIsUploaded == true
    }

    // MARK: Notes devices leave each other

    private var devices: URL { root.deletingLastPathComponent().appendingPathComponent("devices", isDirectory: true) }

    /// Every device's note that is on this Mac; missing ones are asked for. `unread`: they exist, but can't be read now.
    func deviceNotes() -> (notes: [String: DeviceNote], unread: Set<String>) {
        var notes: [String: DeviceNote] = [:], unread = Set<String>()
        for file in ((try? files.contentsOfDirectory(at: devices, includingPropertiesForKeys: nil)) ?? []).prefix(100) {
            let id = file.deletingPathExtension().lastPathComponent
            guard file.pathExtension == "json", DeviceNote.isDevice(id) else { continue }
            guard ArchiveFolder.isDownloaded(file) else {
                try? files.startDownloadingUbiquitousItem(at: file)
                unread.insert(id)
                continue
            }
            var data: Data?
            NSFileCoordinator().coordinate(readingItemAt: file, options: [], error: nil) { data = try? ICloudPolicy.readText($0) }
            if let data { notes[id] = DeviceNote.parse(data) } else { unread.insert(id) }
        }
        return (notes, unread)
    }

    func writeNote(_ note: DeviceNote, id: String) throws {
        guard let data = note.data, data.count <= ICloudPolicy.textLimit else { throw ICloudError.size }
        try coordinate(devices.appendingPathComponent(try ICloudPolicy.deviceFile(id)), .forMerging) { target in
            try files.createDirectory(at: devices, withIntermediateDirectories: true)
            try ICloudPolicy.safe(target, within: devices)
            try data.write(to: target, options: .atomic)
        }
    }

    private func coordinate(_ url: URL, _ options: NSFileCoordinator.WritingOptions, _ action: (URL) throws -> Void) throws {
        var failure: Error?, refused: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: options, error: &refused) { target in
            do {
                guard target.standardizedFileURL.path == url.standardizedFileURL.path else { throw ICloudError.path }
                try action(target)
            } catch { failure = error }
        }
        if let failure { throw failure }
        if refused != nil { throw ICloudError.file }
    }
}
