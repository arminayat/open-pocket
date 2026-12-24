import AVFoundation
import Foundation

/// Transcribes a recording on this Mac with the speech model Hex dictates with, like `hex transcribe`: short pieces of
/// 16 kHz mono WAV to Hex's local `POST /transcriptions`. Nothing leaves the Mac. Hex answers with words only, so the
/// recording is cut at pauses and each line gets its time from where there is speech (`SpeechFrames`).
enum HexTranscriber {
    static let sampleRate = 16_000.0
    /// Hex takes up to 30 seconds at once.
    static let pieceSeconds = 29.5

    /// `isHeld` waits between pieces; `progress` gets 0…1 as pieces finish.
    static func transcribe(_ file: URL, correcting corrections: [WordCorrection] = [], isHeld: @escaping @MainActor () -> Bool = { false },
                           progress: @escaping @MainActor (Double) -> Void) async throws -> (transcript: TranscriptText, model: String) {
        let model = try await HexControl.dictationModel()
        let audio: AVAudioFile
        do { audio = try AVAudioFile(forReading: file) }
        catch { throw HexControl.Failure(message: "This audio file can’t be read.") }
        let total = max(1, Double(audio.length) / audio.processingFormat.sampleRate)
        // A damaged file still gets a transcript, only without times.
        let frames = (try? Data(contentsOf: file, options: .mappedIfSafe)).flatMap { SpeechFrames($0) }
        let plan = frames?.pieces(longest: pieceSeconds) ?? []
        var lines: [TranscriptLine] = [], done = 0.0
        try await pieces(of: audio, ending: { index in
            guard let frames, !plan.isEmpty else { return Int(pieceSeconds * sampleRate) * (index + 1) }
            return index < plan.count - 1 ? Int((frames.end(plan[index]) * sampleRate).rounded()) : .max
        }) { index, samples in
            while await isHeld() { try await Task.sleep(nanoseconds: 500_000_000) }
            if let text = try await send(samples, model: model) {
                let parts = TranscriptText.split(WordCorrections.apply(corrections, to: text), forTimes: true).map(\.text)
                let times = plan.indices.contains(index) ? frames?.times(of: parts, in: plan[index]) : nil
                lines += parts.indices.map { TranscriptLine(text: parts[$0], start: times?[$0].start, end: times?[$0].end) }
            }
            done += Double(samples.count) / sampleRate
            await progress(min(1, done / total))
        }
        return (TranscriptText(lines: lines), String(model.id.prefix(100)))
    }

    /// Converts the file to 16 kHz mono 16-bit and hands over its pieces in order. `ending` tells after how many samples
    /// from the start a piece ends.
    static func pieces(of audio: AVAudioFile, ending: (Int) -> Int, _ body: (Int, [Int16]) async throws -> Void) async throws {
        guard let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: sampleRate, channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: audio.processingFormat, to: target) else {
            throw HexControl.Failure(message: "This audio can’t be converted for Hex.")
        }
        let inputFrames: AVAudioFrameCount = 32_768
        var pending: [Int16] = [], index = 0, taken = 0
        var finished = false
        while !finished {
            try Task.checkCancellation()
            guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: 16_384) else { break }
            var readError: Error?
            let status = converter.convert(to: out, error: nil) { _, inputStatus in
                guard audio.framePosition < audio.length,
                      let input = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: inputFrames) else {
                    inputStatus.pointee = .endOfStream; return nil
                }
                do { try audio.read(into: input, frameCount: inputFrames) } catch { readError = error }
                if input.frameLength == 0 { inputStatus.pointee = .endOfStream; return nil }
                inputStatus.pointee = .haveData
                return input
            }
            if readError != nil || status == .error { throw HexControl.Failure(message: "This audio file can’t be read.") }
            if let p = out.int16ChannelData?[0], out.frameLength > 0 {
                pending.append(contentsOf: UnsafeBufferPointer(start: p, count: Int(out.frameLength)))
            }
            finished = status == .endOfStream || (status == .inputRanDry && out.frameLength == 0)
            while case let size = ending(index) - taken, pending.count >= size {
                try await body(index, Array(pending.prefix(size)))
                pending.removeFirst(size)
                taken += size
                index += 1
            }
        }
        if pending.count > Int(sampleRate / 4) { try await body(index, pending) }   // skip a tail under 0.25 s
    }

    /// One piece; retries while Hex is busy (a dictation always goes first).
    private static func send(_ samples: [Int16], model: (id: String, language: String)) async throws -> String? {
        let body = wav(samples)
        let query = [URLQueryItem(name: "model", value: model.id), URLQueryItem(name: "language", value: model.language)]
        for attempt in 0..<60 {
            try Task.checkCancellation()
            let (status, reply) = try await HexControl.post("/transcriptions", query: query, body: body,
                                                            contentType: "audio/wav", timeout: 120)
            if status == 200 { return (reply?["transcript"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty }
            let code = reply?["code"] as? String ?? ""
            switch code {
            case "queue-full", "resource-exhausted", "model-not-ready":
                if attempt == 59 { break }
                try await Task.sleep(nanoseconds: 2_000_000_000)
            case "no-speech":
                return nil
            case "unsupported-audio":
                throw HexControl.Failure(message: "Hex can’t read this audio.")
            default:
                throw HexControl.Failure(message: "Hex couldn’t transcribe this (\(code.isEmpty ? "HTTP \(status)" : code)).")
            }
        }
        throw HexControl.Failure(message: "Hex stayed busy. Try again in a moment.", isAboutHex: true)
    }

    /// 16-bit mono PCM WAV.
    static func wav(_ samples: [Int16]) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + bytes); d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1); u32(UInt32(sampleRate)); u32(UInt32(sampleRate) * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(bytes)
        samples.withUnsafeBytes { raw in
            for s in raw.bindMemory(to: Int16.self) { withUnsafeBytes(of: s.littleEndian) { d.append(contentsOf: $0) } }
        }
        return d
    }
}
