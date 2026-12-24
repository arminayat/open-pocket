import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct OpenPocketControls: WidgetBundle {
  var body: some Widget {
    RecordingActivityWidget()
    if #available(iOS 18.0, *) { RecordControl() }
  }
}

/// For Control Center, the Lock Screen, the Action button and Apple Watch.
@available(iOS 18.0, *)
struct RecordControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "com.nestorcodecrafters.openpocket.record") {
      ControlWidgetButton(action: StartRecordingIntent()) {
        Label("Record with Pocket", systemImage: "record.circle")
      } actionLabel: { isStarting in
        Label(isStarting ? "Starting…" : "Record with Pocket", systemImage: "record.circle")
      }
      .tint(.red)
    }
    .displayName("Record with Pocket")
    .description("Starts a recording on your Pocket.")
  }
}

struct RecordingActivityWidget: Widget {
  /// The recording and its Stop button are at the top of the list.
  private let list = URL(string: "openpocket://recordings")
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: RecordingActivityAttributes.self) { context in
      HStack(spacing: 14) {
        StateSymbol(state: context.state).font(.title2)
        Words(state: context.state).frame(maxWidth: .infinity, alignment: .leading)
        StopButton(state: context.state)
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 14)
      .widgetURL(list)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) { StateSymbol(state: context.state).font(.title2).padding(.leading, 6) }
        DynamicIslandExpandedRegion(.center) { Words(state: context.state) }
        DynamicIslandExpandedRegion(.trailing) { StopButton(state: context.state).padding(.trailing, 2) }
      } compactLeading: {
        StateSymbol(state: context.state)
      } compactTrailing: {
        if context.state.phase == .recording, let since = context.state.since {
          // The upright island of a folding iPhone is much narrower than the usual one.
          Text(since, style: .timer).font(.caption.weight(.medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            .multilineTextAlignment(.trailing).frame(maxWidth: 48)
        }
      } minimal: {
        StateSymbol(state: context.state)
      }
      .widgetURL(list)
    }
  }
}

private typealias RecordingState = RecordingActivityAttributes.ContentState

private struct StateSymbol: View {
  let state: RecordingState
  var body: some View {
    switch state.phase {
    case .connecting: Image(systemName: "dot.radiowaves.left.and.right").foregroundStyle(.secondary)
    case .recording: Image(systemName: "record.circle.fill").foregroundStyle(.red)
    case .away: Image(systemName: "record.circle").foregroundStyle(.secondary)
    case .stopped: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
    case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
    }
  }
}

private struct Words: View {
  let state: RecordingState
  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      switch state.phase {
      case .connecting: Text("Connecting to your Pocket…").font(.headline)
      case .recording:
        Text("Pocket is recording").font(.headline).lineLimit(1).minimumScaleFactor(0.8)
        if let since = state.since { Text(since, style: .timer).monospacedDigit().foregroundStyle(.secondary) }
      case .away:
        Text("Pocket is out of reach").font(.headline)
        if let since = state.since { Text("It started recording at \(since, style: .time).").font(.subheadline).foregroundStyle(.secondary) }
      case .stopped:
        Text("Recording stopped").font(.headline)
        Text("It arrives in Open Pocket by itself.").font(.subheadline).foregroundStyle(.secondary)
      case .failed:
        Text("Pocket isn’t recording").font(.headline)
        Text(state.message ?? "Try again.").font(.subheadline).foregroundStyle(.secondary)
      }
    }
    .fixedSize(horizontal: false, vertical: true)
  }
}

private struct StopButton: View {
  let state: RecordingState
  var body: some View {
    if state.phase == .recording, #available(iOS 17.0, *) {
      Button(intent: StopRecordingIntent()) { Label("Stop", systemImage: "stop.fill").font(.headline) }.tint(.red)
    }
  }
}
