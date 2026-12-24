import Foundation

/// Checks for fetching recordings, with a stand-in that answers like a Pocket. No Bluetooth.
@MainActor
enum DownloadChecks {
    static func run() async throws {
        let one = RecorderFile(date: "2026-12-22", stamp: "20261222100000", seconds: 60)
        let new = RecorderFile(date: "2026-12-23", stamp: "20261223120000", seconds: 30)
        let press = RecorderFile(date: "2026-12-23", stamp: "20261223120100", seconds: 2)
        let dictated = RecorderFile(date: "2026-12-23", stamp: "20261223120200", seconds: 40)
        let gone = RecorderFile(date: "2026-12-21", stamp: "20261221110000", seconds: 40)
        let old = RecorderFile(date: "2026-12-20", stamp: "20261220080000", seconds: 60)
        let sound = Data((0..<60_000).map { UInt8(truncatingIfNeeded: $0 &* 7) })
        let pocket = FakePocket()
        pocket.files = [old, one, gone, new, press, dictated]
        for file in pocket.files { pocket.audio[file.id] = sound + Data(file.stamp.utf8) }

        var session: PocketSession?
        func connect() {
            let next = PocketSession(step: .milliseconds(5), send: { pocket.receive($0) }, listen: { _ in })
            (session, pocket.session) = (next, next)
        }
        var isFree = true, isOn: Bool? = nil, saved: [String] = []
        var library = PocketDownloads.Library(known: [old.id], deletions: [gone.id: Deletion(id: gone.id, deletedAt: "", keepText: false)], dictations: [dictated.id])
        var hooks = PocketDownloads.Hooks()
        hooks.session = { session }
        hooks.isFree = { isFree }
        hooks.isOn = { isOn }
        hooks.library = { library }
        hooks.download = { file, url, progress in
            do { return try await session!.download(file, to: url, progress: progress) } catch { session?.closed(); connect(); throw error }
        }
        hooks.save = { file, manifest in
            check(try Data(contentsOf: file) == pocket.audio[manifest.id] && [2, 30, 60].contains(manifest.durationSeconds), "complete, with the length the Pocket gave")
            saved.append(manifest.id)
            // The library is read again some time later.
            Task {
                try? await Task.sleep(nanoseconds: 80_000_000)
                library.known?.insert(manifest.id)
            }
        }
        let downloads = PocketDownloads(patience: 0.4, hooks: hooks)

        downloads.look(after: 0)
        try await Task.sleep(nanoseconds: 50_000_000)
        check(pocket.commands.isEmpty, "without a Pocket nothing happens")
        connect()
        library.known = nil
        downloads.look(after: 0)
        try await Task.sleep(nanoseconds: 50_000_000)
        check(pocket.commands.isEmpty, "nor before the library is known")
        library.known = [old.id]
        downloads.look(after: 0)
        await until("without a decision it only says what is new") { downloads.waiting.map(\.id) == [new.id, one.id] }
        check(saved.isEmpty && !pocket.files.contains(gone), "what was deleted elsewhere goes on the Pocket too")

        isOn = true
        downloads.look(after: 0)
        await until("then it fetches, newest first") { saved == [new.id, one.id] }
        await until("and is done") { downloads.waiting.isEmpty && downloads.receiving == nil }
        pocket.commands = []
        downloads.look(after: 0)
        try await Task.sleep(nanoseconds: 50_000_000)
        check(pocket.commands.isEmpty, "and doesn't ask again without a reason")

        // Another device may have fetched it, and iCloud is slower than the Pocket.
        library.isShared = true
        let shared = RecorderFile(date: "2026-12-23", stamp: "20261223130000", seconds: 30), mine = RecorderFile(date: "2026-12-23", stamp: "20261223140000", seconds: 30)
        for file in [shared, mine] { pocket.files.append(file); pocket.audio[file.id] = sound }
        downloads.started(mine.stamp)
        downloads.connected()
        downloads.look(after: 0)
        await until("one made while this Mac listened comes at once") { saved.last == mine.id }
        await until("the other one waits for iCloud") { downloads.isAskingICloud && downloads.waiting == [shared] }
        await until("but not forever") { saved.last == shared.id }

        // Trouble.
        let broken = RecorderFile(date: "2026-12-23", stamp: "20261223150000", seconds: 30)
        pocket.files.append(broken)
        pocket.audio[broken.id] = sound
        pocket.cutAt = 3
        downloads.started(broken.stamp)
        downloads.stopped()
        downloads.look(after: 0)
        await until("says when one didn't arrive") { downloads.problem != nil }
        let count = saved.count
        pocket.cutAt = nil
        downloads.fetchNow()
        await until("and gets it the next time") { saved.count == count + 1 && downloads.problem == nil }

        // One the Pocket won't delete holds nothing up.
        try await Task.sleep(nanoseconds: 100_000_000)
        library.deletions[broken.id] = Deletion(id: broken.id, deletedAt: "", keepText: false)
        pocket.keeps = true
        let after = RecorderFile(date: "2026-12-24", stamp: "20261224060000", seconds: 30)
        pocket.files.append(after)
        pocket.audio[after.id] = sound
        pocket.commands = []
        downloads.started(after.stamp)
        downloads.stopped()
        downloads.look(after: 0)
        await until("what is new still comes") { saved.last == after.id }
        downloads.look(after: 0)
        try await Task.sleep(nanoseconds: 100_000_000)
        check(pocket.commands.filter { $0.hasPrefix("D&") }.count == 1 && pocket.files.contains(broken), "tried once")
        (pocket.keeps, pocket.silent) = (false, ["D"])
        downloads.connected()
        downloads.look(after: 0)
        await until("again on the next connection") { pocket.commands.filter { $0.hasPrefix("D&") }.count == 2 }
        await until("it gave up") { session?.isBusy == false }
        try await Task.sleep(nanoseconds: 50_000_000)
        pocket.silent = []
        downloads.connected()
        downloads.look(after: 0)
        await until("and then it is gone") { !pocket.files.contains(broken) }
        check(Set(saved).count == saved.count, "nothing was fetched twice")

        // After a new recording only the latest days are listed. Older ones stay on offer.
        isOn = nil
        let late = [("2026-12-10", "20261210080000"), ("2026-12-11", "20261211080000"), ("2026-12-12", "20261212080000")]
            .map { RecorderFile(date: $0.0, stamp: $0.1, seconds: 30) }
        pocket.files += late
        downloads.connected()
        downloads.look(after: 0)
        await until("all are offered") { downloads.waiting == late.reversed() }
        let newest = RecorderFile(date: "2026-12-24", stamp: "20261224070000", seconds: 30)
        pocket.files.append(newest)
        downloads.stopped()
        downloads.look(after: 0)
        await until("and the new one with them") { downloads.waiting == [newest] + late.reversed() }
        let meanwhile = RecorderFile(date: "2026-12-24", stamp: "20261224070500", seconds: 30)
        pocket.listed = { day in
            guard day == meanwhile.date else { return }
            pocket.listed = nil
            pocket.files.append(meanwhile)
            downloads.stopped()
        }
        downloads.stopped()
        downloads.look(after: 0)
        await until("also one that ended while the Pocket was being listed") { downloads.waiting.first == meanwhile }

        // A thought is asked for, however short it is.
        let thought = RecorderFile(date: "2026-12-24", stamp: "20261224080000", seconds: 2)
        pocket.files.append(thought)
        pocket.audio[thought.id] = sound
        library.wanted = [thought.id]
        isOn = false
        let before = saved.count
        downloads.stopped()
        downloads.look(after: 0)
        await until("it comes, and nothing else") { saved.last == thought.id && downloads.receiving == nil }
        check(saved.count == before + 1 && downloads.waiting.contains(newest))

        isFree = false
        pocket.commands = []
        downloads.connected()
        downloads.look(after: 0)
        try await Task.sleep(nanoseconds: 50_000_000)
        check(pocket.commands.isEmpty, "leaves a Pocket in use alone")
        session = nil
        downloads.disconnected()
        check(PocketDownloads.day(of: "PH261223235959") == "2026-12-23" && PocketDownloads.day(of: "x") == nil, "days from names")
    }
}
