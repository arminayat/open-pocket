import Foundation

/// Answers like a Pocket. What it does in each situation follows the protocol notes; it is no proof for a real one.
@MainActor
final class FakePocket {
  var files: [RecorderFile] = []
  var audio: [String: Data] = [:]
  var recording: String?
  /// Says it is idle although it records.
  var lies = false
  var silent: Set<String> = []
  /// Answers only after the key.
  var needsKey = false
  var isSignedIn = false
  var keeps = false
  var wrongCount = false
  /// Firmware 1.8.9: the packet that closes a block comes twice.
  var doubles = false
  /// Ends a transfer early, or goes quiet in the middle.
  var cutAt: Int?
  var hangs = false
  /// Splits every message in two and joins it with the next one.
  var ragged = false
  var commands: [String] = []
  /// Told once the list of a day has gone out.
  var listed: ((_ day: String) -> Void)?
  weak var session: PocketSession?
  private var rest = Data()

  func receive(_ data: Data) {
    let command = String(String(decoding: data, as: UTF8.self).dropFirst(4))
    commands.append(command)
    let parts = command.split(separator: "&").map(String.init)
    guard !silent.contains(parts[0]), !needsKey || isSignedIn || parts[0] == "SK" else { return }
    Task {
      try? await Task.sleep(for: .milliseconds(1))
      await answer(parts)
    }
  }

  private func answer(_ parts: [String]) async {
    switch parts[0] {
    case "SK":
      isSignedIn = parts[1] == "0123456789abcdef"
      say("SK&\(isSignedIn ? "OK" : "ERR")")
    case "BAT": say("BAT&87")
    case "FW": say("FW&1.8.9")
    case "T": say("T&OK")
    case "REC": say("REC&CON")
    case "STE": say("STE&\(recording != nil && !lies ? 1 : 0)")
    case "LIST_DIRS":
      let days = Array(Set(files.map(\.date))).sorted()
      days.forEach { say("DIRS&\($0)") }
      say("DIRS_SUM&\(days.count + (wrongCount ? 1 : 0))")
    case "LIST":
      let day = files.filter { $0.date == parts[1] }
      day.forEach { say("F&\($0.date)&\($0.stamp)&\($0.seconds)") }
      say("LIST&\(day.count)")
      listed?(parts[1])
    case "D":
      if !keeps { files.removeAll { $0.id == "\(parts[1])/\(parts[2])" } }
      say("D")
    case "STA":
      if recording == nil { recording = "20261223130500"; say("STA&20261223130500") } else { recording = nil; say("STO") }
    case "STO":
      recording = nil
      say("STO")
    case "U": await sendAudio(audio["\(parts[1])/\(parts[2])"] ?? Data())
    default: break
    }
  }

  func say(_ text: String) {
    let message = Data("MCU&\(text)".utf8)
    guard ragged else { session?.received(control: message); return }
    let half = message.count / 2
    session?.received(control: rest + message.prefix(half))
    rest = message.suffix(from: half)
    session?.received(control: rest)
    rest = Data()
  }

  private func sendAudio(_ data: Data) async {
    var packets: [Data] = [], start = 0
    while start < data.count {
      // Packets end at every block, as on the real one.
      let end = min(start + 244, (start / 4096 + 1) * 4096, data.count)
      packets.append(data.subdata(in: start..<end))
      if doubles, end % 4096 == 0 { packets.append(data.subdata(in: start..<end)) }
      start = end
    }
    say("U&\(packets.reduce(0) { $0 + $1.count })")
    try? await Task.sleep(for: .milliseconds(60))
    for (index, packet) in packets.enumerated() {
      if let cutAt, index >= cutAt { break }
      session?.received(audio: packet)
      if index % 40 == 0 { await Task.yield() }
    }
    if !hangs { say("OFF") }
  }
}
