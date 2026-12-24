import Foundation

/// Playing a dictation into Pocket Mic, with a stand-in for the device. Nothing is heard.
@MainActor
enum PlayerChecks {
    static func run() async throws {
        queue()
        lowCut()
        try await player()
    }

    private static func queue() {
        let queue = SoundQueue()
        func take(_ count: Int) -> [Float] {
            var out = [Float](repeating: 9, count: count)
            out.withUnsafeMutableBufferPointer { queue.take(into: $0) }
            return out
        }
        check(take(3) == [0, 0, 0] && queue.taken == 0, "silence when there is nothing")
        queue.add([1, 2, 3, 4])
        check(take(3) == [1, 2, 3] && queue.waiting == 1)
        queue.add([5])
        check(take(4) == [4, 5, 0, 0] && queue.taken == 5 && queue.waiting == 0, "in order, then silence")
        // Long dictations: what was taken is thrown away in between.
        var next: Float = 0, isInOrder = true
        for round in 0..<50 {
            queue.add((0..<1000).map { Float(round * 1000 + $0) })
            for value in take(900) { isInOrder = isInOrder && value == next; next += 1 }
        }
        check(isInOrder && queue.waiting == 5000, "nothing is lost or heard twice")
    }

    private static func lowCut() {
        /// How much of a tone is left, in dB.
        func level(_ frequency: Double) -> Double {
            var filter = LowCut(rate: 16_000), tone = (0..<16_000).map { Float(sin(2 * .pi * frequency * Double($0) / 16_000)) }
            filter.apply(to: &tone)
            let rest = tone.suffix(8000)
            return 10 * log10(rest.reduce(0) { $0 + Double($1 * $1) } / Double(rest.count) * 2)
        }
        check(abs(level(1000) + 4) < 0.2 && abs(level(140) + 7) < 0.3, "a voice only gets the headroom: \(level(1000)), \(level(140))")
        check(level(50) < -20 && level(25) < -30, "rumble goes: \(level(50)), \(level(25))")
    }

    private static func player() async throws {
        let sound = (0..<100).reduce(into: Data()) { data, _ in data += SoundChecks.frame }
        func feed(_ player: PocketMicPlayer, _ sound: Data) {
            for at in stride(from: 0, to: sound.count, by: 134) { player.feed(sound.subdata(in: at..<min(at + 134, sound.count))) }
        }

        let device = FakeDevice()
        var player = PocketMicPlayer(reduceBoom: true, output: device.output)
        check(!player.hasSound && player.secondsLeft == 0)
        feed(player, sound)
        check(player.hasSound && device.starts == 0 && player.secondsLeft > 3.4, "it waits until someone listens: \(player.secondsLeft)")
        player.play()
        check(device.starts == 1 && device.rate == 16_000)
        let isDone = await player.finish()
        check(isDone && player.secondsLeft == 0 && device.taken > 16_000 * 34 / 10, "and then plays everything: \(device.taken)")
        player.stop()
        check(!device.isOn)
        feed(player, sound)
        check(player.secondsLeft == 0, "nothing piles up after the end")

        // macOS stops it, or it never starts to take anything.
        let lazy = FakeDevice()
        lazy.deadStarts = 2
        player = PocketMicPlayer(reduceBoom: false, output: lazy.output)
        feed(player, sound)
        player.play()
        let left = player.secondsLeft
        var now = Date()
        for _ in 0..<2 {
            now += 0.4
            player.check(now: now)
        }
        check(lazy.starts == 1, "it gets a second")
        for _ in 0..<2 {
            now += 1.1
            player.check(now: now)
        }
        check(lazy.starts == 3 && player.secondsLeft == left, "then it is started again, and nothing is lost meanwhile")
        let isPlayed = await player.finish()
        check(isPlayed && lazy.starts == 3 && player.problem == nil)
        player.stop()

        // A quiet moment isn't a problem.
        let idle = FakeDevice()
        player = PocketMicPlayer(reduceBoom: false, output: idle.output)
        feed(player, sound)
        _ = await player.finish()
        for _ in 0..<5 {
            now += 60
            player.check(now: now)
        }
        check(idle.starts == 1, "nor is a pause in the sound")
        player.stop()

        let broken = FakeDevice()
        broken.failure = DeviceOutput.Failure(status: -10851)
        player = PocketMicPlayer(reduceBoom: false, output: broken.output)
        feed(player, sound)
        player.play()
        for _ in 0..<10 {
            now += 1.1
            player.check(now: now)
        }
        let isBroken = await !player.finish()
        check(isBroken && player.isStuck && broken.starts == 5, "it gives up: \(broken.starts)")
        check(player.problem?.localizedDescription == "The sound couldn’t go to Pocket Mic (-10851).")
    }
}

/// Takes the sound like a device would, only faster.
@MainActor
final class FakeDevice: SoundOutput {
    private(set) var starts = 0, taken = 0, rate = 0.0, isOn = false
    /// The first ones take nothing.
    var deadStarts = 0
    var failure: Error?
    private var queue: SoundQueue?

    nonisolated init() {}

    var output: PocketMicPlayer.Output {
        { queue, rate in
            MainActor.assumeIsolated { (self.queue, self.rate) = (queue, rate) }
            return self
        }
    }

    nonisolated func start() throws { try MainActor.assumeIsolated { try begin() } }
    nonisolated func stop() { MainActor.assumeIsolated { isOn = false } }

    private func begin() throws {
        starts += 1
        if let failure { throw failure }
        isOn = true
        guard starts > deadStarts else { return }
        let round = starts
        Task {
            while isOn, starts == round, let queue {
                var out = [Float](repeating: 0, count: 4096)
                let before = queue.taken
                out.withUnsafeMutableBufferPointer { queue.take(into: $0) }
                taken += queue.taken - before
                try? await Task.sleep(nanoseconds: 1_000_000)
            }
        }
    }
}
