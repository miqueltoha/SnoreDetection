import ActivityKit
import SwiftUI
import WidgetKit

struct SnoreDetectionLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SnoreLiveActivityAttributes.self) { context in
            SnoreLiveActivityLockScreenView(context: context)
                .activityBackgroundTint(.blue.opacity(0.18))
                .activitySystemActionForegroundColor(.blue)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Seguiment", systemImage: "moon.zzz.fill")
                        .font(.caption)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.snoreCount, format: .number)
                        .font(.title3.bold())
                        .foregroundStyle(.orange)
                        .accessibilityLabel("Roncs")
                }

                DynamicIslandExpandedRegion(.bottom) {
                    SnoreLiveActivityStatsView(context: context)
                }
            } compactLeading: {
                Image(systemName: "moon.zzz.fill")
                    .foregroundStyle(.indigo)
            } compactTrailing: {
                Text(context.state.snoreCount, format: .number)
                    .foregroundStyle(.orange)
            } minimal: {
                Image(systemName: "moon.zzz.fill")
                    .foregroundStyle(.indigo)
            }
        }
    }
}

private struct SnoreLiveActivityLockScreenView: View {
    let context: ActivityViewContext<SnoreLiveActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Seguiment del son", systemImage: "moon.zzz.fill")
                    .font(.headline)
                Spacer()
                Text(context.attributes.sessionStart, style: .timer)
                    .monospacedDigit()
                    .font(.headline)
            }

            SnoreLiveActivityStatsView(context: context)
        }
        .padding()
    }
}

private struct SnoreLiveActivityStatsView: View {
    let context: ActivityViewContext<SnoreLiveActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 16) {
                Label("\(context.state.snoreCount)", systemImage: "waveform.path.ecg")
                Label(
                    String(format: "%.3f", context.state.backgroundNoise),
                    systemImage: "speaker.wave.2.fill"
                )
                if context.state.possibleApneaCount > 0 {
                    Label(
                        "\(context.state.possibleApneaCount)",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(.orange)
                }
            }

            Label(context.state.latestSound, systemImage: "waveform")
                .lineLimit(1)
                .truncationMode(.tail)

            HStack(spacing: 12) {
                Label {
                    Text(context.state.updatedAt, style: .time)
                } icon: {
                    Image(systemName: "clock")
                }
                Label(context.state.availableMemory, systemImage: "memorychip")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .font(.caption)
    }
}

#Preview("Lock Screen", as: .content, using: SnoreLiveActivityAttributes(sessionStart: .now)) {
    SnoreDetectionLiveActivity()
} contentStates: {
    SnoreLiveActivityAttributes.ContentState(
        snoreCount: 4,
        backgroundNoise: 0.018,
        latestSound: "Snoring",
        possibleApneaCount: 1,
        updatedAt: .now,
        availableMemory: "1.2 GB"
    )
}
