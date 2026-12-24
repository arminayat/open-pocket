import AVFoundation
import Foundation

/// Live sound that is joined in its middle, as after a transfer.
@MainActor
enum SoundChecks {
    /// A silent frame of the Pocket: 144 bytes for 36 ms. Its unused part holds the header of another format, whose frames
    /// would be as long as twelve of these, so Apple's parser sees it confirmed.
    private static let frame = Data([0xff, 0xf3, 0x48, 0xc0]) + Data(count: 16) + Data([0xff, 0xfd, 0xe8, 0x00]) + Data(count: 120)

    static func run() throws {
        let sound = (0..<200).reduce(into: Data()) { data, _ in data += frame }
        for start in [0, 1, 7, 20, 21, 100, 143] {
            let joined = Data(sound.dropFirst(start))
            check(SoundFrame.first(in: joined) == (144 - start) % 144, "the first frame after \(start) bytes")
            let heard = decoded(joined)
            check(heard.rate == 16000 && heard.seconds > 6.9, "joined after \(start) bytes: \(heard)")
        }
        check(SoundFrame.first(in: frame) == nil && SoundFrame.first(in: frame + frame.prefix(4)) == 0, "one header alone may be chance")
        check(SoundFrame.first(in: Data((0..<4000).map { UInt8(truncatingIfNeeded: $0 &* 37) })) == nil, "noise has none")
        // MPEG-1 Layer III, 48 kHz, 384 bytes a frame: a Pocket that ever sends this is still heard.
        let other = (0..<100).reduce(into: Data()) { data, _ in data += Data([0xff, 0xfb, 0x94, 0xc0]) + Data(count: 380) }
        let heard = decoded(other)
        check(heard.rate == 48000 && heard.seconds > 2.2, "another format is left to Apple's parser: \(heard)")
    }

    /// Comes in packets, as over Bluetooth.
    private static func decoded(_ sound: Data) -> (rate: Double, seconds: Double) {
        let decoder = MP3Decoder()
        var rate = 0.0, seconds = 0.0
        decoder.onPCM = { rate = $0.format.sampleRate; seconds += Double($0.frameLength) / rate }
        for at in stride(from: 0, to: sound.count, by: 134) { decoder.feed(sound.subdata(in: at..<min(at + 134, sound.count))) }
        return (rate, seconds)
    }
}
