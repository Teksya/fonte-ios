import ActivityKit
import SwiftUI
import WidgetKit
import FonteKit

extension ShapeStyle where Self == Color {
    /// Le bleu de Fonte, celui du site (#2563eb), plus clair en mode sombre (comme `Style.swift` dans l'app).
    static var fonte: Color { FonteColor.accent }
}

private enum FonteColor {
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 77 / 255, green: 134 / 255, blue: 247 / 255, alpha: 1)
            : UIColor(red: 37 / 255, green: 99 / 255, blue: 235 / 255, alpha: 1)
    })
}

@main
struct FonteWidgetsBundle: WidgetBundle {
    var body: some Widget {
        RestLiveActivity()
        NextWorkoutWidget()
        TodayWidget()
        #if APP_INTENTS
        StartWorkoutControl()
        AddWaterControl()
        #endif
    }
}

/// Le repos sur l'écran verrouillé et dans la Dynamic Island : compte à rebours et série suivante.
struct RestLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RestActivityAttributes.self) { context in
            RestContent(context: context)
                // nil : le fond du système (verre sur iOS 26), qui suit le mode clair ou sombre.
                .activityBackgroundTint(nil)
                .activitySystemActionForegroundColor(.fonte)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Repos", systemImage: "timer").font(.caption).foregroundStyle(.fonte)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    countdown(context.state).font(.title2.bold()).frame(width: 70)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(context.state.nextLabel).font(.subheadline.bold()).lineLimit(1)
                        if let target = context.state.nextTarget { Text(target).font(.caption).foregroundStyle(.secondary) }
                        progress(context.state)
                        RestButtons(state: context.state)
                    }
                }
            } compactLeading: {
                Image(systemName: "timer").foregroundStyle(.fonte)
            } compactTrailing: {
                countdown(context.state).frame(width: 44).foregroundStyle(.fonte)
            } minimal: {
                Image(systemName: "timer").foregroundStyle(.fonte)
            }
        }
        // Apple Watch (Smart Stack, watchOS 11+) et CarPlay : une version compacte.
        .supplementalActivityFamilies([.small])
    }
}

/// Écran verrouillé de l'iPhone, ou petit format sur l'Apple Watch.
private struct RestContent: View {
    @Environment(\.activityFamily) private var family
    let context: ActivityViewContext<RestActivityAttributes>

    var body: some View {
        switch family {
        case .small: WatchRest(context: context)
        default: LockScreenRest(context: context)
        }
    }
}

/// Sur la montre : le compte à rebours en grand, la série suivante en dessous.
private struct WatchRest: View {
    let context: ActivityViewContext<RestActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Image(systemName: "timer").foregroundStyle(.fonte)
                countdown(context.state).font(.system(.title2, design: .rounded).bold())
            }
            Text(context.state.nextLabel).font(.caption2).lineLimit(1)
            if let target = context.state.nextTarget { Text(target).font(.caption2).foregroundStyle(.fonte) }
        }
        .padding(8)
    }
}

private struct LockScreenRest: View {
    let context: ActivityViewContext<RestActivityAttributes>

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Repos · \(context.attributes.workoutName)", systemImage: "timer").font(.caption.weight(.semibold)).foregroundStyle(.fonte)
                    Text(context.state.nextLabel).font(.headline).lineLimit(1)
                    if let target = context.state.nextTarget { Text(target).font(.subheadline).foregroundStyle(.secondary) }
                }
                Spacer()
                countdown(context.state).font(.system(size: 40, weight: .bold, design: .rounded)).frame(width: 110)
            }
            progress(context.state)
            RestButtons(state: context.state)
        }
        .padding()
    }
}

/// +15 s, Passer et Série faite, sans ouvrir l'app. Seulement dans le build Xcode : xtool n'enregistre pas
/// encore les App Intents (drapeau APP_INTENTS, voir project.yml).
private struct RestButtons: View {
    let state: RestActivityAttributes.ContentState

    var body: some View {
        #if APP_INTENTS
        HStack(spacing: 8) {
            if state.endsAt > .now {
                Button(intent: RestAddTimeIntent()) { Label("15 s", systemImage: "plus") }
                Button(intent: RestSkipIntent()) { Label("Passer", systemImage: "forward.end") }
            }
            if state.nextSetId != nil {
                Button(intent: RestSetDoneIntent()) { Label("Série faite", systemImage: "checkmark") }
                    .tint(.fonte)
            }
        }
        .font(.caption.weight(.semibold))
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .frame(maxWidth: .infinity, alignment: .leading)
        #else
        EmptyView()
        #endif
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
            .tint(.fonte)
    }
}
