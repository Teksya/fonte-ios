// Les widgets de l'écran d'accueil et de l'écran verrouillé. Ils lisent le résumé que l'app écrit dans le groupe
// d'apps (`WidgetSnapshot`) : ils n'ouvrent pas la base et ne calculent rien.
import SwiftUI
import WidgetKit
import FonteKit

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    /// Le résumé date d'un autre jour : le journal repart de zéro.
    let isToday: Bool
    /// Rien d'écrit encore (app jamais ouverte, ou groupe d'apps indisponible).
    let isEmpty: Bool

    var protein: Double { isToday ? snapshot.protein : 0 }
    var kcal: Double { isToday ? snapshot.kcal : 0 }
    var waterMl: Int { isToday ? snapshot.waterMl : 0 }
    var proteinLeft: Double { max(0, snapshot.proteinTarget - protein) }
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: .placeholder, isToday: true, isEmpty: false)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry(at: .now))
    }

    /// Une entrée maintenant, une autre juste après minuit (le journal du jour repart à zéro).
    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let midnight = Calendar.current.startOfDay(for: .now).addingTimeInterval(86_400 + 60)
        completion(Timeline(entries: [entry(at: .now), entry(at: midnight)], policy: .after(midnight)))
    }

    private func entry(at date: Date) -> SnapshotEntry {
        guard let snapshot = WidgetSnapshot.load() else {
            return SnapshotEntry(date: date, snapshot: .placeholder, isToday: false, isEmpty: true)
        }
        return SnapshotEntry(date: date, snapshot: snapshot, isToday: snapshot.day == WidgetSnapshot.dayKey(date), isEmpty: false)
    }
}

private func liters(_ ml: Int) -> String {
    Format.number(Double(ml) / 1000, maxDecimals: 1) + " L"
}

// MARK: - Aujourd'hui (nutrition)

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "fr.fonte.today", provider: SnapshotProvider()) { entry in
            TodayView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "fonte://nutrition"))
        }
        .configurationDisplayName("Aujourd'hui")
        .description("Protéines, calories et eau du jour.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct TodayView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        if entry.isEmpty {
            Text("Ouvre Fonte pour voir ta journée.").font(.caption).foregroundStyle(.secondary)
        } else {
            switch family {
            case .accessoryCircular:
                Gauge(value: min(entry.protein, entry.snapshot.proteinTarget), in: 0...max(entry.snapshot.proteinTarget, 1)) {
                    Text("P")
                } currentValueLabel: {
                    Text("\(Int(entry.proteinLeft))")
                }
                .gaugeStyle(.accessoryCircular)
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    Text("Protéines \(Int(entry.protein))/\(Int(entry.snapshot.proteinTarget)) g").font(.headline)
                    Text("Eau \(liters(entry.waterMl))" + (entry.snapshot.waterTargetMl.map { " / \(liters($0))" } ?? ""))
                    if let kcalTarget = entry.snapshot.kcalTarget { Text("\(Int(entry.kcal)) / \(Int(kcalTarget)) kcal") }
                }
                .font(.caption)
            case .accessoryInline:
                Text("\(Int(entry.proteinLeft)) g de protéines à prendre")
            case .systemMedium:
                HStack(spacing: 16) {
                    ProteinRing(entry: entry)
                    VStack(alignment: .leading, spacing: 8) {
                        if let kcalTarget = entry.snapshot.kcalTarget {
                            Metric(label: "Calories", value: "\(Int(entry.kcal)) / \(Int(kcalTarget)) kcal", progress: entry.kcal / max(kcalTarget, 1))
                        }
                        Metric(label: "Eau", value: liters(entry.waterMl) + (entry.snapshot.waterTargetMl.map { " / \(liters($0))" } ?? ""),
                               progress: entry.snapshot.waterTargetMl.map { Double(entry.waterMl) / Double(max($0, 1)) })
                    }
                }
            default:
                VStack(spacing: 8) {
                    ProteinRing(entry: entry)
                    Label(liters(entry.waterMl), systemImage: "drop.fill").font(.caption).foregroundStyle(.cyan)
                }
            }
        }
    }
}

private struct ProteinRing: View {
    let entry: SnapshotEntry

    var body: some View {
        let progress = entry.protein / max(entry.snapshot.proteinTarget, 1)
        ZStack {
            Circle().stroke(Color.fonte.opacity(0.2), lineWidth: 9)
            Circle().trim(from: 0, to: min(progress, 1)).stroke(Color.fonte, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(Int(entry.protein))").font(.title3.bold()).monospacedDigit()
                Text("/ \(Int(entry.snapshot.proteinTarget)) g").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(width: 84, height: 84)
    }
}

private struct Metric: View {
    let label: String
    let value: String
    let progress: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit()
            if let progress { ProgressView(value: min(max(progress, 0), 1)).tint(.fonte) }
        }
    }
}

// MARK: - Prochaine séance

struct NextWorkoutWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "fr.fonte.next-workout", provider: SnapshotProvider()) { entry in
            NextWorkoutView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: entry.snapshot.workoutInProgress == nil ? "fonte://seance/demarrer" : "fonte://seance"))
        }
        .configurationDisplayName("Prochaine séance")
        .description("La séance à faire, et ta régularité de la semaine. Touche pour démarrer.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryInline])
    }
}

private struct NextWorkoutView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    private var title: String {
        if let active = entry.snapshot.workoutInProgress { return active }
        return entry.snapshot.nextRoutine ?? "Séance libre"
    }

    private var caption: String { entry.snapshot.workoutInProgress == nil ? "Prochaine séance" : "En cours" }

    private var week: String {
        let count = entry.isEmpty ? 0 : entry.snapshot.workoutsThisWeek
        return "\(count) séance\(count > 1 ? "s" : "") cette semaine"
    }

    var body: some View {
        switch family {
        case .accessoryInline:
            Label(title, systemImage: "figure.strengthtraining.traditional")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(caption).font(.caption)
                Text(title).font(.headline).lineLimit(1)
                Text(week).font(.caption)
            }
        default:
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "figure.strengthtraining.traditional").font(.title2).foregroundStyle(.fonte)
                Spacer(minLength: 0)
                Text(caption).font(.caption).foregroundStyle(.secondary)
                Text(title).font(.headline).lineLimit(2)
                Text(week).font(.caption2).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
