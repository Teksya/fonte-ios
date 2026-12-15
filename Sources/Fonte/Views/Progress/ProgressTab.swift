import SwiftUI
import SwiftData
import Charts
import FonteKit

/// Les progrès : chiffres de la semaine, régularité, séries par muscle, et chaque exercice fait.
struct ProgressTab: View {
    @Query(filter: #Predicate<Workout> { $0.endedAt != nil }, sort: \Workout.startedAt, order: .reverse) private var workouts: [Workout]

    private var lastWeek: [Workout] { workouts.filter { $0.startedAt > Date.now.addingTimeInterval(-7 * 86_400) } }

    /// Semaines (lundi → dimanche) d'affilée avec au moins une séance, jusqu'à cette semaine (ou la précédente).
    private var streak: Int {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        let weeks = Set(workouts.compactMap { calendar.dateInterval(of: .weekOfYear, for: $0.startedAt)?.start })
        guard var cursor = calendar.dateInterval(of: .weekOfYear, for: .now)?.start else { return 0 }
        if !weeks.contains(cursor) { cursor = calendar.date(byAdding: .weekOfYear, value: -1, to: cursor) ?? cursor }
        var count = 0
        while weeks.contains(cursor) {
            count += 1
            cursor = calendar.date(byAdding: .weekOfYear, value: -1, to: cursor) ?? cursor
        }
        return count
    }

    /// Séries de travail par muscle, 7 derniers jours.
    private var setsPerMuscle: [(muscle: Muscle, sets: Int)] {
        var counts: [Muscle: Int] = [:]
        for workout in lastWeek {
            for entry in workout.entries {
                guard let muscle = entry.exercise?.muscle, muscle != .cardio else { continue }
                counts[muscle, default: 0] += entry.doneSets.filter { $0.type.isWorking }.count
            }
        }
        return counts.map { ($0.key, $0.value) }.sorted { $0.sets > $1.sets }
    }

    /// Les exercices déjà faits, du plus récent au plus ancien.
    private var doneExercises: [Exercise] {
        var seen = Set<PersistentIdentifier>()
        return workouts.flatMap(\.orderedEntries).compactMap(\.exercise).filter { seen.insert($0.persistentModelID).inserted }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("7 derniers jours") {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        tile("\(lastWeek.count)", "séances")
                        tile("\(lastWeek.map(\.workingSetCount).reduce(0, +))", "séries")
                        tile("\(Format.number(lastWeek.map(\.volume).reduce(0, +) / 1000, maxDecimals: 1)) t", "volume")
                        tile("\(streak)", streak > 1 ? "semaines d'affilée" : "semaine d'affilée")
                    }
                    .padding(.vertical, 4)
                }
                if !setsPerMuscle.isEmpty {
                    Section {
                        Chart(setsPerMuscle, id: \.muscle) { row in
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
                    if doneExercises.isEmpty { Text("Termine une séance pour voir tes courbes.").foregroundStyle(.secondary) }
                    ForEach(doneExercises) { exercise in
                        NavigationLink { ExerciseDetailView(exercise: exercise) } label: { ExerciseRow(exercise: exercise) }
                    }
                }
            }
            .navigationTitle("Progrès")
        }
    }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title2.bold()).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
    }
}
