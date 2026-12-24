import SwiftUI

/// The player at the bottom of a recording.
struct PlayerBar: View {
    @ObservedObject var player: RecordingPlayer
    @ObservedObject var page: RecordingsPage
    var bytes: Int

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 2) {
                IconButton(icon: "gobackward.5", label: "Back 5 seconds", size: 15) { player.seek(to: player.position - 5) }.disabled(!canSeek)
                Button(action: player.toggle) {
                    Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.background)
                        .frame(width: 38, height: 38).background(Circle().fill(isEnabled ? Palette.ink : Palette.faint)).contentShape(Circle())
                }
                .buttonStyle(.plain).disabled(!isEnabled).help(label).accessibilityLabel(label)
                IconButton(icon: "goforward.5", label: "Forward 5 seconds", size: 15) { player.seek(to: player.position + 5) }.disabled(!canSeek)
            }
            Text(RecordingNote.clock(player.position)).frame(minWidth: 34, alignment: .trailing)
            Track(player: player, isEnabled: canSeek)
            if let status {
                Text(status.text).foregroundStyle(status.isProblem ? Palette.warn : Palette.muted).lineLimit(2).frame(maxWidth: 230, alignment: .trailing)
            } else { Text(RecordingNote.clock(player.duration)) }
            if player.isPlaying, !page.isFollowing {
                Button { page.isFollowing = true } label: { Label("Follow", systemImage: "text.line.first.and.arrowtriangle.forward") }
                    .buttonStyle(SmallButtonStyle()).help("Scroll along with the sound again")
            }
        }
        .font(.system(size: 12)).foregroundStyle(Palette.muted).monospacedDigit()
        .padding(.horizontal, 20).padding(.vertical, 10)
        .background(Palette.background)
    }

    private var isEnabled: Bool {
        switch player.state {
        case .ready, .playing, .inCloud, .failed: return true
        case .missing, .downloading, .checking: return false
        }
    }
    private var canSeek: Bool { player.state == .ready || player.state == .playing }
    private var icon: String { player.isPlaying ? "pause.fill" : "play.fill" }
    private var label: String { player.isPlaying ? "Pause" : player.state == .inCloud ? "Get the audio from iCloud and play it" : "Play" }

    private var status: (text: String, isProblem: Bool)? {
        switch player.state {
        case .inCloud: return ("In iCloud · \(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))", false)
        case .downloading(let percent): return ("Getting it from iCloud…\(percent.map { " \($0)%" } ?? "")", false)
        case .failed(let message): return (message, true)
        case .missing, .checking, .ready, .playing: return nil
        }
    }
}

/// Where the sound is; click or drag to go elsewhere.
private struct Track: View {
    @ObservedObject var player: RecordingPlayer
    var isEnabled: Bool

    private var fraction: Double { player.duration > 0 ? min(1, max(0, player.position / player.duration)) : 0 }

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.segment).frame(height: 5)
                Capsule().fill(Palette.orange).frame(width: max(5, space.size.width * fraction), height: 5)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                if isEnabled, space.size.width > 0 { player.seek(to: value.location.x / space.size.width * player.duration) }
            })
        }
        .frame(height: 20)
        .accessibilityElement().accessibilityLabel("Playback position").accessibilityValue(RecordingNote.clock(player.position))
        .accessibilityAdjustableAction { direction in player.seek(to: player.position + (direction == .increment ? 15 : -15)) }
    }
}
