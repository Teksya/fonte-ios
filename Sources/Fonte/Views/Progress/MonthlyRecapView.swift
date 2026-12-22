import SwiftUI
import GRDB
import FonteKit

/// Le bilan du mois, à parcourir mois par mois et à partager en image.
struct MonthlyRecapView: View {
    @State private var month = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now
    /// La première séance : inutile de remonter plus loin.
    @State private var first = LiveQuery<Date?>(nil) { db in
        try Date.fetchOne(db, sql: "SELECT startedAt FROM workout WHERE endedAt IS NOT NULL ORDER BY startedAt LIMIT 1")
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Button { move(-1) } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("Mois précédent")
                        .disabled(first.value.map { $0 >= month } ?? true)
                    Spacer()
                    Text(month.formatted(.dateTime.month(.wide).year()).capitalized).font(.headline)
                    Spacer()
                    Button { move(1) } label: { Image(systemName: "chevron.right") }
                        .accessibilityLabel("Mois suivant")
                        .disabled(Calendar.current.isDate(month, equalTo: .now, toGranularity: .month))
                }
                .buttonStyle(.borderless)
            }
            MonthRecapSections(month: month).id(month)
        }
        .navigationTitle("Bilan du mois")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func move(_ months: Int) {
        if let next = Calendar.current.date(byAdding: .month, value: months, to: month) { month = next }
    }
}

private struct MonthRecapSections: View {
    @State private var data: LiveQuery<MonthRecap>
    @State private var shareImage: Image?

    init(month: Date) {
        _data = State(initialValue: LiveQuery(MonthRecap(month: month)) { db in try MonthRecap.load(month, db) })
    }

    var body: some View {
        let recap = data.value
        if recap.figures.workouts == 0 {
            Section { Text("Pas de séance ce mois-ci.").foregroundStyle(.secondary) }
        } else {
            Section {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                    StatTile(value: "\(recap.figures.workouts)", label: "séances", symbol: "figure.strengthtraining.traditional",
                             detail: change(recap, \.workouts))
                    StatTile(value: "\(recap.figures.sets)", label: "séries de travail", symbol: "checklist",
                             detail: change(recap, \.sets))
                    StatTile(value: "\(Format.number(recap.figures.volume / 1000, maxDecimals: 1)) t", label: "volume", symbol: "scalemass",
                             detail: change(recap.figures.volume - recap.previous.volume, unit: " kg", recap))
                    StatTile(value: ProgressTab.duration(recap.figures.minutes), label: "temps d'entraînement", symbol: "timer",
                             detail: change(recap, \.minutes, unit: " min"))
                }
                .cardRow()
            } footer: {
                if recap.isCurrent { Text("Le mois n'est pas fini : il est comparé au mois d'avant à la même date.") }
            }
            // L'image suit les données : une séance corrigée ou synchronisée la refait.
            .task(id: recap) { shareImage = renderShareImage(recap) }

            Section("Jours d'entraînement") {
                MonthDots(month: recap.month, days: recap.days, on: .fonteFill, off: Color(.tertiarySystemFill))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            if !recap.muscles.isEmpty {
                Section("Séries par muscle") {
                    let most = Double(recap.muscles.first?.sets ?? 1)
                    ForEach(recap.muscles) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(item.muscle.label)
                                Spacer()
                                Text("\(item.sets)").monospacedDigit().foregroundStyle(.secondary)
                            }
                            ProgressView(value: Double(item.sets), total: most)
                        }
                        .padding(.vertical, 2)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if !recap.records.isEmpty {
                Section("Records battus") {
                    ForEach(recap.records) { record in
                        NavigationLink { ExerciseDetailView(exercise: record.exercise) } label: {
                            LabeledContent {
                                Text(Format.kg(record.e1rm)).monospacedDigit()
                            } label: {
                                Text(record.exercise.name)
                                Text("\(Format.kg(record.weight)) × \(record.reps)")
                            }
                        }
                    }
                }
            }
            if let shareImage {
                Section {
                    ShareLink(item: shareImage, preview: SharePreview("Bilan du mois", image: shareImage)) {
                        Label("Partager le bilan en image", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
    }

    private func change(_ recap: MonthRecap, _ key: KeyPath<DashboardFigures.Week, Int>, unit: String = "") -> String? {
        change(Double(recap.figures[keyPath: key] - recap.previous[keyPath: key]), unit: unit, recap)
    }

    /// Rien à comparer si le mois d'avant est vide.
    private func change(_ diff: Double, unit: String, _ recap: MonthRecap) -> String? {
        guard recap.previous.workouts > 0 else { return nil }
        if diff.rounded() == 0 { return String(localized: "Comme le mois d'avant") }
        return String(localized: "\((diff > 0 ? "+" : "−") + Format.number(abs(diff), maxDecimals: 0) + unit) vs mois d'avant")
    }

    private func renderShareImage(_ recap: MonthRecap) -> Image? {
        guard recap.figures.workouts > 0 else { return nil }
        let renderer = ImageRenderer(content: MonthShareCard(recap: recap))
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}

/// Le mois en pastilles, lundi d'abord : pleines les jours d'entraînement. Sans grille « lazy », pour l'image partagée.
private struct MonthDots: View {
    let month: Date
    let days: Set<Date>
    let on: Color
    let off: Color

    var body: some View {
        let cells = WorkoutCalendarView.cells(of: month)
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(stride(from: 0, to: cells.count, by: 7)), id: \.self) { start in
                HStack(spacing: 10) {
                    ForEach(start..<(start + 7), id: \.self) { index in
                        let date = index < cells.count ? cells[index] : nil
                        Circle()
                            .fill(date.map { days.contains($0) ? on : off } ?? Color.clear)
                            .frame(width: 18, height: 18)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(days.count) jour\(days.count > 1 ? "s" : "") d'entraînement")
    }
}

/// La carte partagée : le mois, les chiffres, les jours, les muscles et les records.
private struct MonthShareCard: View {
    let recap: MonthRecap

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: "FONTE").font(.caption.weight(.heavy)).tracking(2).foregroundStyle(.white.opacity(0.7))
                Text(recap.month.formatted(.dateTime.month(.wide).year()).capitalized).font(.title.bold())
            }
            HStack(spacing: 0) {
                figure("\(recap.figures.workouts)", "séances")
                figure("\(Format.number(recap.figures.volume / 1000, maxDecimals: 1)) t", "volume")
                figure(ProgressTab.duration(recap.figures.minutes), "durée")
            }
            MonthDots(month: recap.month, days: recap.days, on: .white, off: .white.opacity(0.2))
            if !recap.muscles.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Les plus travaillés").font(.caption).foregroundStyle(.white.opacity(0.7))
                    ForEach(recap.muscles.prefix(3)) { item in
                        HStack {
                            Text(item.muscle.label)
                            Spacer()
                            Text("\(item.sets) série\(item.sets > 1 ? "s" : "")").monospacedDigit().foregroundStyle(.white.opacity(0.8))
                        }
                        .font(.subheadline)
                    }
                }
            }
            if !recap.records.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Records battus", systemImage: "trophy.fill").font(.headline).foregroundStyle(.yellow)
                    ForEach(recap.records.prefix(4)) { record in
                        HStack {
                            Text(record.exercise.name).lineLimit(1)
                            Spacer()
                            Text("\(Format.kg(record.weight)) × \(record.reps)").monospacedDigit().foregroundStyle(.white.opacity(0.8))
                        }
                        .font(.subheadline)
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(width: 360, alignment: .leading)
        .background(LinearGradient(colors: [.fonteFill, .fonteFill.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private func figure(_ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title3.bold()).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
