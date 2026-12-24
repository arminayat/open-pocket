import Foundation

/// `--loopback-test <mp3>` plays a file into Pocket Mic at the Pocket's own pace, without a Pocket or a dictation app.
enum LoopbackTest {
    @MainActor static func run(_ file: URL) async -> String {
        let hooks = DictationController.Hooks()
        guard hooks.hasMicrophone() else { return "Pocket Mic isn’t installed" }
        guard let sound = try? Data(contentsOf: file) else { return "can’t read \(file.path)" }
        guard !hooks.isInUse() else { return "an app is using Pocket Mic" }
        let player = PocketMicPlayer(reduceBoom: true, output: hooks.output)
        let began = Date()
        player.play()
        for at in stride(from: 0, to: sound.count, by: 134) {
            player.feed(sound.subdata(in: at..<min(at + 134, sound.count)))
            await sleep(ms: 33)
        }
        let fed = Date().timeIntervalSince(began), isPlayed = await player.finish()
        defer { player.stop() }
        return String(format: "%@ after %.2f s, sent for %.2f s, device in use: %@", isPlayed ? "played" : "failed", Date().timeIntervalSince(began), fed,
                      hooks.isInUse() ? "yes" : "no")
    }
}
