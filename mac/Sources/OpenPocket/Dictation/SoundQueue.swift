import Foundation
import os

/// The Pocket's sound in the order it is to be heard. The main thread puts it in, and the output device takes it out at its
/// own pace on its own thread. What the device hasn't taken stays here, so a device that stops loses nothing.
final class SoundQueue {
    private struct Contents {
        var samples: [Float] = []
        var next = 0
        var taken = 0
    }

    private let contents = OSAllocatedUnfairLock(initialState: Contents())

    /// How many samples the device has taken so far.
    var taken: Int { contents.withLock { $0.taken } }
    var waiting: Int { contents.withLock { $0.samples.count - $0.next } }

    func add(_ new: [Float]) {
        contents.withLock {
            // The device's thread only moves on; what it is done with goes here, where nobody is in a hurry.
            if $0.next > 16_000 {
                $0.samples.removeFirst($0.next)
                $0.next = 0
            }
            $0.samples += new
        }
    }

    /// Fills `out` as far as there is sound, the rest with silence.
    func take(into out: UnsafeMutableBufferPointer<Float>) {
        contents.withLockUnchecked { contents in
            let count = min(out.count, contents.samples.count - contents.next)
            for i in 0..<count { out[i] = contents.samples[contents.next + i] }
            for i in count..<out.count { out[i] = 0 }
            contents.next += count
            contents.taken += count
        }
    }
}
