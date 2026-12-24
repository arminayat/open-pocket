import AppKit

/// What each press of the Pocket's button does, with stand-ins for the Pocket, the dictation app, Pocket Mic and the Mac.
@MainActor
enum DictationChecks {
    static func run() async throws {
        let defaults = UserDefaults.standard
        defer { defaults.removePersistentDomain(forName: ProcessInfo.processInfo.processName) }
        try await typing()
        try await trouble()
        try await sending()
        try await target()
        try await kept()
    }

    private static func typing() async throws {
        let desk = Desk()
        desk.press()
        desk.talk()
        check(desk.phase == .starting && desk.device.starts == 0, "the sound waits until the app listens")
        await until("it listens") { desk.phase == .listening }
        check(desk.log == ["start"])
        desk.talk()
        desk.press()
        check(desk.phase == .finishing, "the page says so at once")
        await until("then it types") { desk.phase == .idle }
        check(desk.log == ["start", "stop", "typed 1", "release"], "\(desk.log)")
        check(desk.device.taken == desk.spoken, "every bit of sound got there: \(desk.device.taken) of \(desk.spoken)")
        check(History.starts.count == 1 && desk.dictation.notice == nil && desk.dictation.kept == nil)

        // It takes its time, longer than the person talks.
        desk.log = []
        desk.app.listensAfter = 40
        desk.press()
        desk.talk()
        desk.press()
        desk.talk()
        check(desk.phase == .finishing, "sound comes a little later than the press")
        try await Task.sleep(nanoseconds: 20_000_000)
        let said = desk.spoken
        desk.talk()
        let other = desk.spoken - said
        await until("still everything is typed") { desk.phase == .idle }
        check(desk.log == ["start", "stop", "typed 2", "release"], "\(desk.log)")
        check(desk.device.taken == said, "but not what belongs to another recording: \(desk.device.taken) of \(said)")

        // The next one begins while this one is still being typed.
        desk.log = []
        desk.app.listensAfter = 0
        desk.press()
        desk.talk()
        desk.press()
        desk.clock += 10
        desk.press()
        desk.talk()
        check(desk.phase == .starting)
        await until("the first one is done") { desk.log.contains("typed 3") }
        desk.press()
        await until("one after the other") { desk.phase == .idle }
        check(desk.log == ["start", "stop", "typed 3", "release", "start", "stop", "typed 4", "release"], "\(desk.log)")
        check(desk.device.taken == desk.spoken - other)

        // Not a microphone.
        for change in [{ $0.paused = true }, { $0.recordingsOnly = true }] as [(SettingsStore) -> Void] {
            let other = Desk()
            change(other.settings)
            other.press()
            other.talk()
            check(other.phase == .idle && other.log.isEmpty)
        }
        let calls = Desk()
        calls.mode = .call
        calls.press()
        check(calls.phase == .idle && calls.log.isEmpty && calls.dictation.notice?.hasPrefix("The switch is in call mode") == true)
    }

    private static func trouble() async throws {
        // The app listens to another microphone.
        var desk = Desk()
        desk.settings.choose(app: .find("superwhisper"))
        desk.settings.shortcut = .openWhispr
        desk.app.listensAfter = .max
        desk.press()
        desk.talk()
        await until("the person is told while they talk") { !desk.news.isEmpty }
        check(desk.news == ["Superwhisper doesn’t hear your Pocket"] && desk.log == ["start"])
        check(desk.dictation.notice == "In Superwhisper’s settings, set the microphone to System default. What you say is kept.")
        desk.clock += 5
        desk.press()
        await until("and at the end") { desk.news.count == 2 }
        check(desk.news.last == "Superwhisper didn’t hear your Pocket" && desk.offers == 1 && desk.device.starts == 0)
        check(desk.dictation.kept?.title == desk.news.last && desk.dictation.kept?.why == "In Superwhisper’s settings, set the microphone to System default.")
        await until("done") { desk.phase == .idle }
        check(desk.log == ["start", "stop", "release"], "its hotkey is pressed all the same: \(desk.log)")
        check(desk.dictation.kept?.seconds == 5 && desk.dictation.kept?.sound == desk.dictation.kept.map { _ in desk.lastSound })

        // It opens its microphone late: the warning goes.
        desk = Desk()
        desk.app.listensAfter = 100
        desk.press()
        desk.talk()
        await until("warned") { desk.news == ["Hex doesn’t hear your Pocket"] }
        await until("then heard") { desk.phase == .listening }
        check(desk.dictation.notice == nil && desk.log == ["start", "forget"])
        desk.press()
        await until("typed") { desk.phase == .idle }
        check(desk.log.contains("typed 1") && desk.device.taken == desk.spoken)

        // It doesn't start.
        desk = Desk()
        desk.app.startFails = "Hex didn’t open."
        desk.press()
        await until("it's a recording then") { desk.news == ["Recording, not typing"] }
        check(desk.phase == .idle && desk.dictation.notice == "Hex didn’t open. Your Pocket saves this as a recording.")
        desk.talk()
        desk.clock += 5
        desk.press()
        await until("whose text can still be had") { desk.dictation.kept != nil }
        check(desk.news == ["Recording, not typing", "Nothing was typed"] && desk.offers == 1 && !desk.log.contains("typed 1"), "\(desk.news)")

        check(desk.dictation.kept?.why == "Hex didn’t open.")

        // That takes longer than the person talks, and Hex isn't there to write it down later.
        desk = Desk()
        desk.app.startFails = "Hex didn’t open."
        desk.hasHex = false
        desk.press()
        desk.talk()
        desk.clock += 5
        desk.press()
        await until("told at the end") { desk.news == ["Nothing was typed"] }
        check(desk.dictation.notice == "Hex didn’t open. What you said is kept as a recording on your Pocket.")
        // Or even longer: the next one is being recorded by then.
        desk.news = []
        desk.press()
        desk.talk()
        desk.clock += 5
        desk.press()
        desk.press()
        await until("each has its own message") { desk.news.count == 2 }
        check(Set(desk.news) == ["Nothing was typed", "Recording, not typing"], "\(desk.news)")

        // It heard nothing.
        desk = Desk()
        desk.app.stopFails = "Hex heard only silence."
        await desk.dictate(seconds: 5)
        check(desk.news == ["Nothing was typed"] && desk.dictation.kept?.why == "Hex heard only silence." && !desk.log.contains("typed 1"))
        await desk.dictate(seconds: 1.5)
        check(desk.news.count == 1 && desk.dictation.notice == "Nothing was typed. Hex heard only silence.", "it may be a press by accident, so only the page says it")
        desk.press()
        check(desk.dictation.notice == nil, "until the next press")

        // It had stopped by itself, with some of the words or without.
        desk = Desk()
        desk.settings.pressAgainSends = true
        desk.app.stopsEarly = true
        desk.press()
        desk.talk()
        desk.clock += 5
        desk.press()
        desk.press()
        await until("done") { desk.phase == .idle }
        try await Task.sleep(nanoseconds: 30_000_000)
        check(desk.news == ["Hex stopped early"] && desk.offers == 1, "\(desk.news)")
        check(!desk.log.contains("typed 1") && !desk.log.contains("return"), "so the recording stays, and nothing is sent: \(desk.log)")

        // The device can't be used.
        desk = Desk()
        desk.device.failure = DeviceOutput.Failure(status: -1)
        desk.press()
        desk.talk()
        await until("tried") { desk.device.starts == 1 }
        desk.clock += 5
        desk.device.failure = nil
        try await Task.sleep(nanoseconds: 1_100_000_000)
        desk.talk()
        desk.press()
        await until("a second try works") { desk.phase == .idle }
        check(desk.log.contains("typed 1") && desk.device.taken == desk.spoken && desk.news.isEmpty, "\(desk.news)")

        // Nothing came from the Pocket.
        desk = Desk()
        desk.press()
        await until("listening") { desk.phase == .listening }
        desk.clock += 5
        desk.press()
        await until("done") { desk.phase == .idle }
        check(desk.log == ["start", "cancel", "release"] && desk.dictation.kept == nil, "\(desk.log)")
        check(desk.dictation.notice == "No sound arrived from your Pocket. What you said is kept as a recording on your Pocket.")

        // The connection breaks off.
        for isReleased in [false, true] {
            desk = Desk()
            desk.isReleased = isReleased
            desk.press()
            desk.talk()
            await until("listening") { desk.phase == .listening }
            desk.clock += 5
            desk.dictation.handle(event: "DISCONNECTED")
            await until("what came is typed") { desk.phase == .idle }
            check(desk.log == ["start", "stop", "release"] && History.starts.count > 0, "and the recording stays: \(desk.log)")
            check(desk.news == (isReleased ? [] : ["Not typing any more"]))
        }

        // The Pocket was sending a recording at the press.
        desk = Desk()
        desk.isLate = true
        await desk.dictate(seconds: 5)
        check(desk.news == ["The first words are missing"] && desk.log == ["start", "stop", "release"])
        desk.dictation.handle(event: RecorderState.missed)
        check(desk.news.last == "Nothing was typed" && desk.dictation.notice?.hasSuffix("longer than 4 seconds.") == true)
        desk.settings.savesThoughts = true
        desk.dictation.handle(event: RecorderState.missed)
        check(desk.dictation.notice?.hasSuffix("For a thought, press twice again.") == true)
        desk.app.stopFails = "Hex heard only silence."
        await desk.dictate(seconds: 0.5)
        check(desk.news.last == "Nothing was typed" && desk.news.count == 4 && !desk.log.contains("thought"),
              "it was longer than this Mac knows: neither a thought nor an accident")

        // Dictation isn't set up yet.
        desk = Desk()
        desk.settings.choose(app: .none)
        desk.press()
        desk.talk()
        await until("told at once") { desk.news == ["Recording, not typing"] }
        check(desk.log.isEmpty && desk.phase == .idle)
        check(desk.dictation.notice == "No dictation app is chosen yet. Your Pocket saves this as a recording. Choose one in Setup to dictate.")
        desk.hasHex = false
        desk.clock += 60
        desk.press()
        await until("the message goes with the recording") { desk.log == ["forget"] }
        check(desk.news.count == 1 && desk.dictation.kept == nil, "without Hex there is no text to offer")
        desk.settings.choose(app: .hex)
        desk.dictation.checkBlocker()
        check(desk.dictation.notice == nil, "nor a reason any more")
    }

    private static func sending() async throws {
        let mail = MacApp(bundleID: "com.example.mail", name: "Mail"), chat = MacApp(bundleID: "com.example.chat", name: "Chat")
        // Off: every press after the end is a new dictation.
        var desk = Desk()
        await desk.dictate(seconds: 5)
        desk.clock += 0.5
        await desk.dictate(seconds: 5)
        check(desk.log.filter { $0.hasPrefix("typed") } == ["typed 1", "typed 2"])

        desk = Desk()
        desk.settings.pressAgainSends = true
        desk.front = mail
        desk.press()
        desk.talk()
        await until("listening") { desk.phase == .listening }
        desk.clock += 5
        desk.press()
        desk.clock += 0.4
        desk.press()
        await until("sent") { desk.log.contains("tick") }
        check(desk.log == ["start", "typed 2", "stop recording", "stop", "typed 1", "release", "return", "tick"], "once the text is there: \(desk.log)")
        check(!desk.isRecording && desk.news.isEmpty)
        desk.clock += 0.4
        desk.press()
        check(desk.phase == .starting, "the press after that is a new dictation")
        desk.talk()
        desk.clock += 5
        desk.press()
        await until("done") { desk.phase == .idle }
        desk.clock += 2.1
        desk.press()
        check(desk.phase == .starting && desk.log.filter { $0 == "return" }.count == 1, "and so is one after a while")

        for (change, why) in [({ $0.front = chat }, "Mail isn’t in front, so Open Pocket didn’t press Return."),
                              ({ $0.isTrusted = false }, "Open Pocket isn’t allowed to press Return yet. Allow it on its Dictate page."),
                              ({ $0.app.types = false }, "Hex typed nothing.")] as [((Desk) -> Void, String)] {
            desk = Desk()
            desk.settings.pressAgainSends = true
            desk.front = mail
            desk.app.isBusy = true
            desk.press()
            desk.talk()
            desk.clock += 5
            desk.press()
            desk.press()
            await until("it types") { desk.phase == .idle }
            change(desk)
            desk.app.isBusy = false
            await until("not sent") { desk.news == ["Not sent"] }
            check(desk.dictation.notice == why && !desk.log.contains("return"))
        }
        desk = Desk()
        desk.settings.pressAgainSends = true
        desk.front = .openPocket
        await desk.dictate(seconds: 5)
        desk.press()
        await until("not sent") { desk.news == ["Not sent"] }
        check(desk.dictation.notice == "Open Pocket itself was in front. Click where the text should go first." && !desk.log.contains("return"))

        // The person is in another app by now, or knows that nothing was typed, and wants to dictate.
        desk = Desk()
        desk.settings.pressAgainSends = true
        desk.front = mail
        await desk.dictate(seconds: 5)
        desk.front = chat
        await desk.dictate(seconds: 5)
        check(desk.log.filter { $0 == "start" }.count == 2 && !desk.log.contains("return"), "\(desk.log)")
        desk.app.stopFails = "Hex heard only silence."
        desk.clock += 60
        await desk.dictate(seconds: 5)
        desk.app.stopFails = nil
        await desk.dictate(seconds: 5)
        check(desk.log.filter { $0 == "start" }.count == 4 && !desk.log.contains("return") && desk.news == ["Nothing was typed"], "\(desk.log)")

        // The person pressed for sending before it was clear that nothing is typed. Only that is said, however short it was.
        desk = Desk()
        desk.settings.pressAgainSends = true
        desk.app.stopFails = "Hex heard only silence."
        desk.press()
        desk.talk()
        desk.clock += 1.5
        desk.press()
        desk.press()
        await until("stopped") { !desk.isRecording && desk.phase == .idle }
        try await Task.sleep(nanoseconds: 30_000_000)
        check(desk.news == ["Nothing was typed"] && !desk.log.contains("return"))

        // The Pocket goes on recording.
        desk = Desk()
        desk.settings.pressAgainSends = true
        desk.ignoresStop = true
        await desk.dictate(seconds: 5)
        desk.press()
        await until("told") { desk.news == ["Check your Pocket"] }
        check(desk.log.filter { $0 == "stop recording" }.count == 3)
        desk.press()
        desk.clock += 5
        desk.press()
        check(desk.phase == .starting, "the next press after that dictates again")
    }

    private static func target() async throws {
        let mail = MacApp(bundleID: "com.example.mail", name: "Mail"), chat = MacApp(bundleID: "com.example.chat", name: "Chat")
        var desk = Desk()
        desk.front = mail
        desk.settings.dictatesInto = chat
        desk.settings.pressAgainSends = true
        desk.press()
        desk.talk()
        await until("listening") { desk.phase == .listening }
        check(desk.log == ["front Chat", "start"] && desk.dictation.targetApp == "Chat", "Hex looks at the app in front when it starts")
        desk.front = mail
        desk.clock += 5
        desk.press()
        desk.clock += 0.4
        desk.press()
        await until("sent") { desk.log.contains("tick") }
        check(desk.log.filter { !$0.hasPrefix("typed") && $0 != "stop recording" } == ["front Chat", "start", "front Chat", "stop", "release", "return", "tick"], "\(desk.log)")

        // It's gone.
        desk = Desk()
        desk.settings.dictatesInto = chat
        desk.canReach = false
        desk.press()
        await until("not begun") { desk.dictation.notice != nil }
        check(desk.log == ["release"] && desk.dictation.notice == "Chat couldn’t be brought to the front. Your Pocket saves this as a recording.")

        for app in ["hex", "openwhispr"] {
            desk = Desk()
            desk.settings.choose(app: .find(app))
            desk.settings.dictatesInto = chat
            desk.settings.pressAgainSends = true
            desk.press()
            desk.talk()
            await until("listening") { desk.phase == .listening }
            (desk.canReach, desk.front) = (false, mail)
            desk.clock += 5
            desk.press()
            await until("done") { desk.phase == .idle }
            if app == "hex" {
                check(desk.log == ["front Chat", "start", "cancel", "release"] && desk.dictation.kept?.why == "Chat couldn’t be brought to the front.")
            } else {
                check(desk.log.contains("typed 1") && desk.news == ["Typed into Mail"], "others can't be stopped from typing: \(desk.news)")
                check(desk.dictation.notice == "Chat couldn’t be brought to the front.")
                desk.press()
                await until("but nothing is sent there") { desk.news.last == "Not sent" }
                check(desk.dictation.notice == "Chat isn’t in front, so Open Pocket didn’t press Return." && !desk.log.contains("return"))
            }
        }

        // A program without a bundle, such as this one, is an app in front like any other. It can't be chosen, because nothing opens it.
        let program = MacApp(.current)
        check(program.bundleID.hasPrefix("process ") && !program.isOpenPocket && !MacApp.running.contains(program), "\(program)")
    }

    private static func kept() async throws {
        let desk = Desk()
        desk.app.stopFails = "Hex heard only silence."
        await desk.dictate(seconds: 5)
        desk.words = nil
        desk.dictation.copyKept()
        check(desk.dictation.kept?.state == .writing)
        await until("Hex can't") { desk.dictation.kept?.state == .failed("Hex isn’t answering.") }
        desk.words = ""
        desk.dictation.copyKept()
        await until("no words") { desk.dictation.kept?.state == .failed("Hex found no words in it.") }
        check(desk.copied == nil && desk.news == ["Nothing was typed", "No text", "No text"])
        desk.words = "Hello there."
        desk.dictation.copyKept()
        await until("the text") { desk.dictation.kept?.state == .copied }
        check(desk.copied == "Hello there." && desk.news.last == "Copied" && desk.written == desk.lastSound, "from all of the sound")
        desk.front = .openPocket
        desk.app.stopFails = nil
        await desk.dictate(seconds: 5)
        check(desk.dictation.kept == nil, "it goes with the next dictation")

        // One that wasn't copied stays.
        desk.app.stopFails = "Hex heard only silence."
        await desk.dictate(seconds: 7)
        desk.app.stopFails = nil
        await desk.dictate(seconds: 5)
        check(desk.dictation.kept?.seconds == 7)

        // Whoever asks for the text in Open Pocket sees there that it's copied.
        desk.words = "Hello again."
        desk.dictation.copyKept()
        await until("the text") { desk.copied == "Hello again." }
        check(desk.dictation.kept?.state == .copied && desk.news.last == "Nothing was typed" && desk.log.last == "forget", "\(desk.news)")

        // Dismissed while Hex writes it down.
        desk.words = "Too late."
        desk.log = []
        desk.dictation.copyKept()
        desk.dictation.forgetKept()
        check(desk.dictation.kept == nil && desk.log == ["forget"], "its notification goes too")
        try await Task.sleep(nanoseconds: 30_000_000)
        check(desk.copied == "Hello again.")
    }
}
