import Foundation

/// One frame of the Pocket's sound: MPEG-2 Layer III, mono.
struct SoundFrame {
    private static let bitrates = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160], rates = [22050, 24000, 16000]

    let length: Int
    let sampleRate: Int

    /// Nil when none begins there.
    init?(_ bytes: UnsafeRawBufferPointer, at: Int) {
        // Sync, MPEG-2, Layer III, mono.
        guard at + 4 <= bytes.count, bytes[at] == 0xff, bytes[at + 1] & 0xfe == 0xf2, bytes[at + 3] >> 6 == 3 else { return nil }
        let rate = Int(bytes[at + 2] >> 2) & 3, bitrate = Int(bytes[at + 2] >> 4)
        guard rate < Self.rates.count, (1..<Self.bitrates.count).contains(bitrate) else { return nil }
        sampleRate = Self.rates[rate]
        length = 72_000 * Self.bitrates[bitrate] / sampleRate + (Int(bytes[at + 2] >> 1) & 1)
    }

    /// Where the first frame begins that another one follows; what looks like a single one may be chance.
    static func first(in sound: Data) -> Int? {
        sound.withUnsafeBytes { bytes in
            bytes.indices.first { at in
                guard let frame = SoundFrame(bytes, at: at) else { return false }
                return SoundFrame(bytes, at: at + frame.length)?.sampleRate == frame.sampleRate
            }
        }
    }
}
