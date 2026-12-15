import SwiftUI
import Charts
import GRDB
import FonteKit

/// Les progrès : chiffres de la semaine, Apple Santé du jour, régularité, séries par muscle, et chaque exercice fait.
struct ProgressTab: View {
    @Environment(HealthService.self) private var health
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

    private struct MuscleCount: Identifiable {
        let muscle: Muscle
        let sets: Int
        var id: Muscle { muscle }
    }

    /// Séries de travail par muscle, 7 derniers jours.
    private var setsPerMuscle: [MuscleCount] {
        var counts: [Muscle: Int] = [:]
        for detail in data.value.week {
            for entry in detail.entries where entry.exercise.muscle != .cardio {
                counts[entry.exercise.muscle, default: 0] += entry.doneSets.filter { $0.type.isWorking }.count
            }
        }
        return counts.map { MuscleCount(muscle: $0.key, sets: $0.value) }.sorted { $0.sets > $1.sets }
    }

    var body: some View {
        let week = data.value.week
        NavigationStack {
            List {
                Section("7 derniers jours") {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        tile("\(week.count)", "séances")
                        tile("\(week.map(\.workingSetCount).reduce(0, +))", "séries")
                        tile("\(Format.number(week.map(\.volume).reduce(0, +) / 1000, maxDecimals: 1)) t", "volume")
                        tile("\(streak)", streak > 1 ? "semaines d'affilée" : "semaine d'affilée")
                    }
                    .padding(.vertical, 4)
                }
                if health.isAuthorized {
                    Section("Aujourd'hui (Apple Santé)") {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                            tile(health.today.steps.map { Format.number($0, maxDecimals: 0) } ?? "—", "pas")
                            tile(health.today.activeKcal.map { "\(Int($0))" } ?? "—", "kcal actives")
                            tile(health.today.restingHeartRate.map { "\(Int($0))" } ?? "—", "FC repos")
                        }
                        .padding(.vertical, 4)
                    }
                }
                if !setsPerMuscle.isEmpty {
                    Section {
                        Chart(setsPerMuscle) { row in
                            BarMark(x: .value("Séries", row.sets), y: .value("Muscle", row.muscle.label))
                                .foregroundStyle(row.sets >= 10 ? Color.green : Color.orange)
                                .annotation(position: .trailing) { Text("\(row.sets)").font(.caption2) }
                        }
                        .frame(height: CGFloat(setsPerMuscle.count) * 28 + 20)
                    } header: {
                        Text("Séries par muscle")
                    } footer: {
                        Text("Repère : 10 à 20 séries de travail par muscle et par semaine pour prendre du muscle.")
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

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title2.bold()).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.secondary.opacity(0.1), in: .rect(cornerRadius: 12))
    }
}
