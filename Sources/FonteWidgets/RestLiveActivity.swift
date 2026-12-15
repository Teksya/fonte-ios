import ActivityKit
import SwiftUI
import WidgetKit
import FonteKit

@main
struct FonteWidgetsBundle: WidgetBundle {
    var body: some Widget {
        RestLiveActivity()
    }
}

/// Le repos sur l'écran verrouillé et dans la Dynamic Island : compte à rebours et série suivante.
struct RestLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RestActivityAttributes.self) { context in
            LockScreenRest(context: context)
                .activityBackgroundTint(Color.black.opacity(0.6))
                .activitySystemActionForegroundColor(.orange)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Repos", systemImage: "timer").font(.caption).foregroundStyle(.orange)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    countdown(context.state).font(.title2.bold()).frame(width: 70)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(context.state.nextLabel).font(.subheadline.bold()).lineLimit(1)
                        if let target = context.state.nextTarget { Text(target).font(.caption).foregroundStyle(.secondary) }
                        progress(context.state)
                    }
                }
            } compactLeading: {
                Image(systemName: "timer").foregroundStyle(.orange)
            } compactTrailing: {
                countdown(context.state).frame(width: 44).foregroundStyle(.orange)
            } minimal: {
                Image(systemName: "timer").foregroundStyle(.orange)
            }
        }
    }
}

private struct LockScreenRest: View {
    let context: ActivityViewContext<RestActivityAttributes>

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Repos · \(context.attributes.workoutName)").font(.caption).foregroundStyle(.orange)
                Text(context.state.nextLabel).font(.headline).lineLimit(1)
                if let target = context.state.nextTarget { Text(target).font(.subheadline).foregroundStyle(.secondary) }
            }
            Spacer()
            countdown(context.state).font(.system(size: 40, weight: .bold, design: .rounded)).frame(width: 110)
        }
        .padding()
        .overlay(alignment: .bottom) { progress(context.state).padding(.horizontal).padding(.bottom, 6) }
    }
}

/// Le système fait défiler le temps tout seul : l'app n'a rien à mettre à jour chaque seconde.
@ViewBuilder
private func countdown(_ state: RestActivityAttributes.ContentState) -> some View {
    if state.endsAt > .now {
        Text(timerInterval: Date.now...state.endsAt, countsDown: true).monospacedDigit().multilineTextAlignment(.trailing)
    } else {
        Text("Go").bold()
    }
}

@ViewBuilder
private func progress(_ state: RestActivityAttributes.ContentState) -> some View {
    let start = state.endsAt.addingTimeInterval(-TimeInterval(state.restSeconds))
    if state.endsAt > start {
        ProgressView(timerInterval: start...state.endsAt, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
            .tint(.orange)
    }
}
