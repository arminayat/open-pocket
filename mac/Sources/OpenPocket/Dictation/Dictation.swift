import Foundation

/// What is said between two presses of the Pocket's button. Main thread.
final class Dictation {
    /// The recording it also is on the Pocket, by its name.
    let name: String
    let began: Date
    /// Its first words are missing here: the Pocket was still sending a recording at the press.
    let isCut: Bool
    /// The app that types it, and what plays it to that app; nil when it can't be typed.
    let driver: DictationDriver?
    let player: PocketMicPlayer?
    /// All of its sound so far, as MP3.
    private(set) var sound = Data()
    private(set) var ended: Date?
    /// False when the connection broke off before the second press.
    private(set) var isComplete = true
    /// The second press came right after the first: nothing is dictated, and a thought is recorded instead.
    private(set) var isThought = false
    /// A press after the end already sent it.
    var isSent = false
    /// The app in front when the dictation app was told to type.
    var target: MacApp?
    /// Whether the dictation app got it, once that is known.
    private(set) var isTyped: Bool?

    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(name: String, began: Date, isCut: Bool, driver: DictationDriver? = nil, player: PocketMicPlayer? = nil) {
        (self.name, self.began, self.isCut, self.driver, self.player) = (name, began, isCut, driver, player)
    }

    /// How long it was; 0 until it ended.
    var seconds: TimeInterval { ended?.timeIntervalSince(began) ?? 0 }

    func hear(_ mp3: Data) {
        sound.append(mp3)
        player?.feed(mp3)
    }

    func end(at now: Date, isComplete: Bool, isThought: Bool = false) {
        (ended, self.isComplete, self.isThought) = (now, isComplete, isThought)
        wakeUp()
    }

    func close(isTyped: Bool) {
        self.isTyped = isTyped
        wakeUp()
    }

    @MainActor func untilEnded() async { while ended == nil { await change() } }

    /// Whether the dictation app got it.
    @MainActor func untilClosed() async -> Bool {
        while isTyped == nil { await change() }
        return isTyped == true
    }

    @MainActor private func change() async { await withCheckedContinuation { waiting.append($0) } }

    private func wakeUp() {
        let all = waiting
        waiting = []
        all.forEach { $0.resume() }
    }
}
