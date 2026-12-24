import AVFoundation

/// Plays one dictation into Pocket Mic. It takes the Pocket's sound from the press on and keeps it until the dictation app
/// listens, so the first words aren't lost, however long the app takes. Main thread.
final class PocketMicPlayer {
    typealias Output = (SoundQueue, _ rate: Double) throws -> SoundOutput

    /// How loud each bit of sound is when it arrives, 0 to 1.
    var onLevel: (Float) -> Void = { _ in }
    /// Why no sound gets to Pocket Mic; nil while it does.
    private(set) var problem: Error?

    /// A device that takes nothing for this long is started again.
    private static let patience: TimeInterval = 1
    private static let tries = 5

    private let queue = SoundQueue()
    private let decoder = MP3Decoder()
    private let makeOutput: Output
    private let reduceBoom: Bool
    private var lowCut: LowCut?
    private var rate: Double?
    private var output: SoundOutput?
    private var isPlaying = false
    private var isStopped = false
    private var progress = (taken: 0, at: Date.distantPast)
    private var starts = 0

    init(reduceBoom: Bool, output: @escaping Output) {
        (self.reduceBoom, makeOutput) = (reduceBoom, output)
        decoder.onPCM = { [weak self] in self?.add($0) }
    }

    /// Whether the Pocket sent any sound.
    var hasSound: Bool { rate != nil }
    /// Seconds of sound the dictation app hasn't got yet.
    var secondsLeft: Double { rate.map { Double(queue.waiting) / $0 } ?? 0 }
    /// The device couldn't be brought to take the sound.
    var isStuck: Bool { starts > Self.tries }

    func feed(_ mp3: Data) {
        guard !isStopped else { return }
        decoder.feed(mp3)
        check()
    }

    /// The dictation app listens now.
    func play() {
        isPlaying = true
        check()
    }

    private func add(_ buffer: AVAudioPCMBuffer) {
        guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else { return }
        var samples = Array(UnsafeBufferPointer(start: channels[0], count: Int(buffer.frameLength)))
        for channel in 1..<max(1, Int(buffer.format.channelCount)) {
            for i in samples.indices { samples[i] += (channels[channel][i] - samples[i]) / Float(channel + 1) }
        }
        onLevel(min(1, (samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)).squareRoot() * 6))
        if rate == nil {
            rate = buffer.format.sampleRate
            if reduceBoom { lowCut = LowCut(rate: buffer.format.sampleRate) }
        }
        lowCut?.apply(to: &samples)
        queue.add(samples)
    }

    /// Starts the device, and starts it anew when it no longer takes the sound. What it hasn't taken is still in the queue.
    func check(now: Date = Date()) {
        guard isPlaying, let rate, !isStuck else { return }
        let taken = queue.taken
        if output != nil {
            if taken != progress.taken { (starts, problem) = (1, nil) }
            if taken != progress.taken || queue.waiting == 0 { progress = (taken, now) }
        }
        guard now.timeIntervalSince(progress.at) > Self.patience else { return }
        if output != nil { log.error("Pocket Mic takes no sound; starting it again") }
        output?.stop()
        output = nil
        starts += 1
        progress = (taken, now)
        guard !isStuck else { return }
        do {
            let new = try makeOutput(queue, rate)
            try new.start()
            output = new
        } catch {
            problem = error
            log.error("Pocket Mic didn't start: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Waits until the dictation app got everything. False when it can't.
    @MainActor
    func finish() async -> Bool {
        play()
        while secondsLeft > 0, !isStuck {
            await sleep(ms: 20)
            check()
        }
        // What the device took is heard a moment later.
        await sleep(ms: 100)
        return hasSound && !isStuck
    }

    func stop() {
        (isPlaying, isStopped) = (false, true)
        output?.stop()
        output = nil
    }
}
