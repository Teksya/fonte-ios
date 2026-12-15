import SwiftUI
import Charts
import GRDB
import FonteKit

/// Les progrès : chiffres de la semaine, Apple Santé du jour, régularité, séries par muscle, et chaque exercice fait.
struct ProgressTab: View {
    @Environment(HealthService.self) private var health
    @State private var stalled = LiveQuery<[StalledExercise]>([]) { db in try Queries.stalledExercises(db) }
    @State private var data = LiveQuery<(week: [WorkoutDetail], starts: [Date], exercises: [Exercise])>(([], [], [])) { db in
        let since = Date.now.addingTimeInterval(-7 * 86_400)
        let week = try Workout.filter(sql: "endedAt IS NOT NULL AND startedAt > ?", arguments: [since]).fetchAll(db)
            .map { try Queries.detail(of: $0, db, withHints: false) }
        let starts = try Date.fetchAll(db, sql: "SELECT startedAt FROM workout WHERE endedAt IS NOT NULL")
        return (week, starts, try Queries.doneExercises(db))
    }

    /// Semaines (lundi → dimanche) d'affilée avec au moins une séance, jusqu'à cette semaine (ou la précédente).
    private var streak: Int {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        let weeks = Set(data.value.starts.compactMap { calendar.dateInterval(of: .weekOfYear, for: $0)?.start })
        guard var cursor = calendar.dateInterval(of: .weekOfYear, for: .now)?.start else { return 0 }
        if !weeks.contains(cursor) { cursor = calendar.date(byAdding: .weekOfYear, value: -1, to: cursor) ?? cursor }
        var count = 0
        while weeks.contains(cursor) {
            count += 1
            cursor = calendar.date(byAdding: .weekOfYear, value: -1, to: cursor) ?? cursor
        }
        return count
    }

    var body: some View {
        let week = data.value.week
        NavigationStack {
            List {
                Section {
                    NavigationLink { HistoryView() } label: {
                        LabeledContent {
                            Text("\(data.value.starts.count)").monospacedDigit()
                        } label: {
                            Label("Historique des séances", systemImage: "clock.arrow.circlepath")
                        }
                    }
                }
                Section("7 derniers jours") {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                        StatTile(value: "\(week.count)", label: "séances", symbol: "figure.strengthtraining.traditional")
                        StatTile(value: "\(week.map(\.workingSetCount).reduce(0, +))", label: "séries", symbol: "checklist")
                        StatTile(value: "\(Format.number(week.map(\.volume).reduce(0, +) / 1000, maxDecimals: 1)) t", label: "volume", symbol: "scalemass")
                        StatTile(value: "\(streak)", label: streak > 1 ? "semaines d'affilée" : "semaine d'affilée", symbol: "flame.fill")
                    }
                    .cardRow()
                }
                if health.isAuthorized {
                    Section("Aujourd'hui (Apple Santé)") {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                            StatTile(value: health.today.steps.map { Format.number($0, maxDecimals: 0) } ?? "—", label: "pas", symbol: "figure.walk", tint: .green)
                            StatTile(value: health.today.activeKcal.map { "\(Int($0))" } ?? "—", label: "kcal actives", symbol: "flame", tint: .red)
                            StatTile(value: health.today.restingHeartRate.map { "\(Int($0))" } ?? "—", label: "FC repos", symbol: "heart.fill", tint: .pink)
                        }
                        .cardRow()
                    }
                }
                MuscleBodySection()
                WeeklyReviewSection()
                if !stalled.value.isEmpty {
                    Section {
                        ForEach(stalled.value) { row in
                            NavigationLink { ExerciseDetailView(exercise: row.exercise) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(row.exercise.name)
                                    Text("1RM estimé : \(Format.kg(row.recent)) sur les 3 dernières séances, record \(Format.kg(row.best))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    } header: {
                        Label("Stagnation", systemImage: "pause.circle")
                    } footer: {
                        Text("Pas de nouveau record sur les 3 dernières séances. Essaie une semaine de décharge (−10 % de charge), une autre fourchette de répétitions, ou une variante de l'exercice.")
                    }
                }
                Section("Exercices") {
                    if data.value.exercises.isEmpty { Text("Termine une séance pour voir tes courbes.").foregroundStyle(.secondary) }
                    ForEach(data.value.exercises) { exercise in
                        NavigationLink { ExerciseDetailView(exercise: exercise) } label: { ExerciseRow(exercise: exercise) }
                    }
                }
            }
            .navigationTitle("Progrès")
            .refreshable { await health.refreshToday() }
            .task { await health.refreshToday() }
        }
    }
}
