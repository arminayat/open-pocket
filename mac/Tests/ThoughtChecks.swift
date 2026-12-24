import Foundation

/// From two quick presses to a thought with its words, with stand-ins for the Pocket, the dictation app, the library, Hex and
/// Reminders.
@MainActor
enum ThoughtChecks {
    static func run() async throws {
        let defaults = UserDefaults.standard
        defer { defaults.removePersistentDomain(forName: ProcessInfo.processInfo.processName) }
        try await presses()
        try await words()
        try await brokenLink()
    }

    private static func presses() async throws {
        let mail = MacApp(bundleID: "com.example.mail", name: "Mail"), chat = MacApp(bundleID: "com.example.chat", name: "Chat")
        var desk = Desk()
        desk.settings.savesThoughts = true
        desk.press()
        await until("listening") { desk.phase == .listening }
        desk.clock += 0.6
        desk.press()
        check(desk.phase == .idle && desk.log.last != "thought", "nothing is dictated")
        await until("a thought is recorded, and Hex is told to type nothing") { desk.log.count == 4 }
        check(Set(desk.log) == ["start", "thought", "cancel", "release"] && desk.news.isEmpty, "\(desk.log)")
        check(desk.pauses.contains(500), "but not in the same second, whose name both recordings would have: \(desk.pauses)")

        // Even before the app has started.
        desk = Desk()
        desk.settings.savesThoughts = true
        desk.press()
        desk.press()
        await until("a thought") { desk.log.contains("thought") && desk.log.contains("release") }
        check(desk.log.filter { $0 != "cancel" }.count == 2 && desk.news.isEmpty, "\(desk.log)")
        await desk.dictate(seconds: 3)
        check(desk.log.contains("typed 2"), "then one press dictates again")

        // A third press right after them is for a dictation.
        desk.log = []
        for _ in 0..<3 { desk.press() }
        desk.talk()
        try await Task.sleep(nanoseconds: 30_000_000)
        desk.clock += 3
        desk.press()
        await until("done") { desk.phase == .idle }
        check(desk.log.contains("typed 4") && !desk.log.contains("thought"), "\(desk.log)")

        // The app that gets the text stays where it is for a thought, and comes to the front for a dictation.
        desk = Desk()
        desk.settings.savesThoughts = true
        desk.settings.dictatesInto = chat
        desk.front = mail
        desk.press()
        try await Task.sleep(nanoseconds: 5_000_000)
        desk.press()
        await until("a thought") { desk.log.contains("thought") && desk.log.contains("release") }
        check(desk.log.count == 2 && desk.front == mail, "\(desk.log)")
        desk.press()
        desk.talk()
        await until("listening") { desk.phase == .listening }
        check(desk.log.suffix(2) == ["front Chat", "start"] && desk.front == chat, "\(desk.log)")

        // Switched off, or with an app that can't be told to type nothing.
        for change in [{ _ in }, { $0.savesThoughts = true; $0.choose(app: .find("openwhispr")) }] as [(SettingsStore) -> Void] {
            desk = Desk()
            change(desk.settings)
            await desk.dictate(seconds: 0.6)
            check(desk.log == ["start", "stop", "typed 1", "release"], "\(desk.log)")
        }

        // Something keeps dictation from working. A thought is a recording, so it begins all the same, and nobody speaks of dictating.
        for state in [HexControl.State.needsMicLab, .notInstalled] {
            desk = Desk()
            desk.settings.savesThoughts = true
            desk.dictation.hexState = state
            desk.press()
            desk.press()
            await until("a thought") { desk.log.contains("thought") }
            check(desk.log == ["thought"] && desk.news.isEmpty && desk.dictation.notice == nil, "\(desk.log) \(desk.news)")
            desk.press()
            await until("one press was for a dictation") { desk.news == ["Recording, not typing"] }
        }
        // Hex doesn't open.
        desk = Desk()
        desk.settings.savesThoughts = true
        desk.app.startFails = "Hex didn’t open."
        desk.press()
        await until("failed") { desk.log == ["release"] }
        desk.press()
        await until("a thought") { desk.log.contains("thought") }
        check(desk.news.isEmpty && desk.dictation.notice == nil, "\(desk.news) \(desk.dictation.notice ?? "")")
    }

    /// Stand-ins for what a thought needs, and what happened to them.
    @MainActor
    private final class Shelf {
        var library: [String: LibraryRecording] = [:], log: [String] = [], failures: [String: String] = [:], isReminding = false
        var clock = Date()
        /// The Pocket's real state, for the link.
        var pocket = RecorderState()
        lazy var thoughts = open()

        func open() -> Thoughts {
            var hooks = Thoughts.Hooks()
            hooks.record = { [unowned self] in
                log.append("record")
                _ = pocket.want(.recording, now: clock)
            }
            hooks.find = { [unowned self] in library[$0] }
            hooks.transcribe = { [unowned self] in log.append("transcribe \($0.manifest.timestamp)") }
            hooks.failure = { [unowned self] in failures[$0.manifest.id] }
            hooks.remind = { [unowned self] text, _ in
                if isReminding { log.append("remind \(text)") }
                return isReminding
            }
            hooks.tick = { [unowned self] in log.append("tick") }
            hooks.tell = { [unowned self] in log.append("\($0): \($1)") }
            hooks.forget = { [unowned self] in log.append("forget") }
            hooks.now = { [unowned self] in clock }
            return Thoughts(patience: 0.05, hooks: hooks)
        }

        /// A message from the Pocket. Returns what goes back.
        @discardableResult
        func hear(_ event: String) -> RecorderState.Next? {
            let next = pocket.handle(event, now: clock)
            thoughts.handle(event, pocket)
            return next
        }

        /// The Pocket is idle and does what it's asked.
        func start(_ stamp: String) {
            check(hear("MCU&STE&0") == .send("STA"))
            hear("MCU&STA&\(stamp)")
        }
    }

    private static let stamp = "20261224100000", id = "2026-12-24/20261224100000"
    private static let unheard = "Your thought isn’t being recorded yet: Press your Pocket’s button once, and talk after the tick."

    private static func recording(said: String? = nil) -> LibraryRecording {
        var r = LibraryRecording(manifest: RecordingsChecks.manifest(stamp, sha: String(repeating: "a", count: 64)))
        r.transcript = said.map { .init(kind: .transcript, text: $0, updatedAt: "2026-12-24T10:00:00.000Z") }
        return r
    }

    private static func words() async throws {
        let shelf = Shelf()
        _ = shelf.pocket.want(.recording, now: shelf.clock)
        shelf.start("20261224090000")
        check(shelf.thoughts.waiting.isEmpty && shelf.log.isEmpty, "a recording made with a click isn't one")
        shelf.hear("MCU&STO")
        shelf.thoughts.begin()
        shelf.start(stamp)
        check(shelf.log.first == "record" && shelf.log.last == "tick" && shelf.thoughts.waiting == [id])
        let before = shelf.log.count
        try await Task.sleep(nanoseconds: 80_000_000)
        shelf.thoughts.changed()
        check(shelf.log.count == before, "it isn't here yet")

        // The app is quit before it arrives.
        shelf.log = []
        shelf.thoughts = shelf.open()
        shelf.library[id] = recording()
        shelf.thoughts.changed()
        shelf.thoughts.changed()
        check(shelf.thoughts.waiting == [id] && shelf.log == ["transcribe \(stamp)"], "Hex is asked once: \(shelf.log)")
        shelf.library[id] = recording(said: "Buy milk.")
        shelf.thoughts.changed()
        await until("the person is told") { shelf.log.last == "Thought saved: Buy milk." }
        check(shelf.thoughts.waiting.isEmpty && shelf.thoughts.latest == id && UserDefaults.standard.stringArray(forKey: "thoughts") == [])
        shelf.thoughts.changed()
        check(shelf.log.count == 2, "once")

        shelf.isReminding = true
        (shelf.log, shelf.library) = ([], [id: recording(said: "Call the printer.")])
        shelf.hear("MCU&STO")
        shelf.thoughts.begin()
        shelf.start(stamp)
        check(shelf.log == ["record", "tick"], "what was said about the last one may stay: \(shelf.log)")
        shelf.thoughts.changed()
        await until("also as a reminder") { shelf.log.last == "Thought saved, also in Reminders: Call the printer." }
        check(shelf.log.contains("remind Call the printer."))

        // No words, and a Hex that can't.
        for (said, why, shown) in [("", nil, "Hex found no words in it."), (nil, "Hex isn’t answering.", "Hex isn’t answering.")] as [(String?, String?, String)] {
            let shelf = Shelf()
            shelf.library = [id: recording(said: said)]
            shelf.thoughts.begin()
            shelf.start(stamp)
            shelf.thoughts.changed()
            shelf.failures[id] = why
            shelf.thoughts.changed()
            check(shelf.log.last == "Thought saved without its words: \(shown)" && shelf.thoughts.waiting.isEmpty, "\(shelf.log)")
        }
    }

    /// The Pocket doesn't begin. One press of its button is then enough, whatever happens to the link meanwhile.
    private static func brokenLink() async throws {
        for (what, happens) in [
            ("nothing", { $0.clock += 30 }),
            ("before an answer", { $0.hear("DISCONNECTED"); $0.clock += 30 }),
            ("after `STA`", { $0.hear("MCU&STE&0"); $0.hear("DISCONNECTED"); $0.clock += 6; $0.hear("MCU&STE&0") }),
            ("after it failed", { $0.hear("MCU&STE&0"); $0.clock += 9; $0.pocket.expire(now: $0.clock); $0.hear("DISCONNECTED"); $0.clock += 6; $0.hear("MCU&STE&0") }),
            ("it had begun, and a press ended it", { $0.hear("MCU&STE&0"); $0.hear("DISCONNECTED"); $0.clock += 6; $0.hear("MCU&STO") })
        ] as [(String, @MainActor (Shelf) -> Void)] {
            let shelf = Shelf()
            shelf.thoughts.begin()
            await until("the person hears of it") { shelf.log.count == 2 }
            check(shelf.log.last == unheard && shelf.thoughts.latest == nil)
            happens(shelf)
            check(shelf.log.count == 2, "\(what): \(shelf.log)")
            shelf.hear("MCU&STA&\(stamp)")
            check(shelf.log.suffix(2) == ["forget", "tick"] && shelf.thoughts.waiting.contains(id), "\(what): \(shelf.log)")
        }

        // It had begun, or the person pressed its button while the link was down.
        var shelf = Shelf()
        let known = shelf.thoughts.waiting.count
        shelf.thoughts.begin()
        shelf.hear("MCU&STE&0")
        shelf.hear("DISCONNECTED")
        shelf.clock += 6
        shelf.hear("MCU&STE&1")
        check(shelf.log.last == "tick" && shelf.thoughts.waiting.count == known, "the person can talk, but which recording it is isn't known")
        shelf.hear("MCU&STE&1")
        check(shelf.log.filter { $0 == "tick" }.count == 1)

        // It never began. What is recorded with a click an hour later isn't one.
        shelf = Shelf()
        shelf.thoughts.begin()
        shelf.clock += 3600
        _ = shelf.pocket.want(.recording, now: shelf.clock)
        shelf.start("20261224110000")
        check(shelf.log == ["record"] && shelf.thoughts.waiting.count == known, "\(shelf.log)")
    }
}
