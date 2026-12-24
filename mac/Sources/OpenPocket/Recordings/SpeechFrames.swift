import Foundation

/// Pocket records MPEG-2 Layer III, 16 kHz, mono. How loud each frame is can be read from its header, so a long recording
/// is cut at pauses, and the text of a piece gets times, without listening to the audio.
/// The same method as `src/lib/audio/mp3.ts`, which was measured against known speech.
struct SpeechFrames {
    /// A stretch of audio that is transcribed on its own, in frames.
    struct Piece: Equatable {
        var first: Int
        var last: Int
    }

    let secondsPerFrame: Double
    /// Which frames hold speech: clearly louder than the recording's quiet parts.
    let speech: [Bool]

    init(secondsPerFrame: Double, speech: [Bool]) {
        self.secondsPerFrame = secondsPerFrame
        self.speech = speech
    }

    /// Nil when the file isn't in Pocket's format from start to end.
    init?(_ data: Data) {
        let bitrates = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160], rates = [22050, 24000, 16000]
        var gain: [UInt8] = [], sampleRate = 0
        let complete = data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> Bool in
            var at = 0
            while at + 13 <= bytes.count {
                // Sync, MPEG-2, Layer III, mono.
                guard bytes[at] == 0xff, bytes[at + 1] & 0xfe == 0xf2, bytes[at + 3] >> 6 == 3 else { return false }
                let rate = Int(bytes[at + 2] >> 2) & 3, bitrate = Int(bytes[at + 2] >> 4)
                guard rate < rates.count, (1..<bitrates.count).contains(bitrate), sampleRate == 0 || sampleRate == rates[rate] else { return false }
                sampleRate = rates[rate]
                // Side information follows the header and an optional checksum; the gain is its bits 30 to 37.
                let side = at + 4 + (bytes[at + 1] & 1 == 1 ? 0 : 2)
                gain.append(((bytes[side + 3] & 3) << 6) | (bytes[side + 4] >> 2))
                at += 72_000 * bitrates[bitrate] / sampleRate + (Int(bytes[at + 2] >> 1) & 1)
            }
            return at >= bytes.count
        }
        guard complete, !gain.isEmpty else { return nil }
        self.init(secondsPerFrame: 576 / Double(sampleRate), speech: Self.speech(in: gain))
    }

    static func speech(in gain: [UInt8]) -> [Bool] {
        var counts = [Int](repeating: 0, count: 256)
        for value in gain { counts[Int(value)] += 1 }
        func percentile(_ share: Double) -> Int {
            var left = Double(gain.count) * share
            for value in 0..<256 { left -= Double(counts[value]); if left < 0 { return value } }
            return 255
        }
        let quiet = percentile(0.02), loud = percentile(0.9)
        // Too little difference between quiet and loud: treat everything alike rather than guess.
        guard loud - quiet >= 6 else { return [Bool](repeating: true, count: gain.count) }
        let threshold = Double(quiet) + Double(loud - quiet) * 0.35
        var speech = [Bool](repeating: false, count: gain.count)
        for index in gain.indices where Double(gain[index]) >= threshold {
            // The frames next to speech belong to it, so soft beginnings and ends of words don't count as pauses.
            for near in max(0, index - 1)...min(gain.count - 1, index + 1) { speech[near] = true }
        }
        return speech
    }

    func start(_ piece: Piece) -> Double { Double(piece.first) * secondsPerFrame }
    func end(_ piece: Piece) -> Double { Double(piece.last) * secondsPerFrame }

    /// Pieces of at most `longest` seconds, each cut in the middle of the longest pause nearby.
    func pieces(longest: Double) -> [Piece] {
        let limit = max(1, Int(longest / secondsPerFrame))
        var pieces: [Piece] = [], from = 0
        while from < speech.count {
            var to = min(speech.count, from + limit)
            if to < speech.count {
                var best = 0, run = 0
                // Look for a pause in the second half of the piece; without one, cut at the limit.
                for index in (from + limit / 2)..<(from + limit) {
                    run = speech[index] ? 0 : run + 1
                    if run > best { best = run; to = index + 1 - run / 2 }
                }
            }
            pieces.append(Piece(first: from, last: to))
            from = to
        }
        return pieces
    }

    /// A place where one part of a text can end and the next begin.
    private struct Cut {
        var frame: Int
        /// Speech frames before it.
        var spoken: Int
        /// Quiet frames right before it.
        var pause: Int
    }

    /// When each part of a piece's text was said. Longer parts take longer to say and most end at a pause, so this finds
    /// the pauses that fit all parts best together.
    func times(of parts: [String], in piece: Piece) -> [(start: Double, end: Double)] {
        let whole = parts.map { _ in (start: start(piece), end: end(piece)) }
        let frames = piece.first..<min(speech.count, piece.last)
        let total = frames.reduce(0) { $0 + (speech[$1] ? 1 : 0) }
        guard total > 0, !parts.isEmpty else { return whole }

        // A few letters more for every part: short answers take longer than their length suggests.
        let weights = parts.map { Double($0.utf16.count + 6) }
        let perLetter = Double(total) / weights.reduce(0, +)
        let expected = weights.map { $0 * perLetter }
        // Without enough pauses, a part can also end where its length says.
        var guesses: [Double] = [], sum = 0.0
        for length in expected.dropLast() { sum += length; guesses.append(sum) }

        var cuts: [Cut] = [], spoken = 0, pause = 0, end = piece.first
        for frame in frames {
            guard speech[frame] else { pause += 1; continue }
            var guessed = false
            while let next = guesses.first, next <= Double(spoken) { guesses.removeFirst(); guessed = true }
            if pause > 0 || guessed || cuts.isEmpty { cuts.append(Cut(frame: frame, spoken: spoken, pause: pause)) }
            spoken += 1
            pause = 0
            end = frame + 1
        }
        cuts.append(Cut(frame: end, spoken: total, pause: 0))
        let finish = cuts.count - 1
        guard finish >= parts.count else { return whole }

        var costs = [Double](repeating: .infinity, count: cuts.count)
        costs[0] = 0
        var previous: [[Int]] = []
        for (part, length) in expected.enumerated() {
            var next = [Double](repeating: .infinity, count: cuts.count), from = [Int](repeating: 0, count: cuts.count)
            let tolerance = length * 0.3 + 0.35 / secondsPerFrame
            let isLast = part == parts.count - 1
            for to in isLast ? finish..<(finish + 1) : 1..<finish {
                let reward = isLast ? 0 : 2 * min(1, Double(cuts[to].pause) * secondsPerFrame / 0.6)
                for start in 0..<to where costs[start] < .infinity {
                    let off = (Double(cuts[to].spoken - cuts[start].spoken) - length) / tolerance
                    let cost = costs[start] + off * off - reward
                    if cost < next[to] { next[to] = cost; from[to] = start }
                }
            }
            costs = next
            previous.append(from)
        }
        var chosen = [finish]
        for from in previous.reversed() { chosen.insert(from[chosen[0]], at: 0) }
        return parts.indices.map {
            (Double(cuts[chosen[$0]].frame) * secondsPerFrame, Double(cuts[chosen[$0 + 1]].frame) * secondsPerFrame)
        }
    }
}
