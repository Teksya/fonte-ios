import SwiftUI
import GRDB
import FonteKit

// Les séries qui manquent cette semaine : ce qui est fait depuis lundi, plus les séances encore prévues dans la rotation,
// face au repère de 10 séries par muscle (FonteKit/WeeklyVolume.swift). Avec des exercices pour les rattraper.

struct MissingSets: Identifiable, Hashable {
    var gap: MuscleGap
    /// Des exercices pour ce muscle, ceux que tu fais déjà d'abord.
    var suggestions: [Exercise]
    var id: Muscle { gap.muscle }
}

extension Queries {
    /// `days` : séances visées par semaine (profil). Vide sans objectif, en semaine de décharge, ou avec moins de
    /// 3 séances sur les 4 dernières semaines : on ne parle pas de retard à quelqu'un qui commence.
    static func missingSets(days: Int, _ db: Database) throws -> [MissingSets] {
        guard days > 0, !DeloadPlan.isDeloadWeek(), let monday = TrainingWeek.start(of: .now) else { return [] }
        let recent = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout WHERE endedAt IS NOT NULL AND startedAt >= ?",
                                      arguments: [Date.now.addingTimeInterval(-28 * 86_400)]) ?? 0
        guard recent >= 3 else { return [] }
        let workouts = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout WHERE endedAt IS NOT NULL AND startedAt >= ?", arguments: [monday]) ?? 0
        let done = try setsByMuscle(db, sql: """
            SELECT exercise.muscle AS muscle, COUNT(*) AS n
            FROM workoutSet JOIN workoutEntry ON workoutEntry.id = workoutSet.entryId JOIN workout ON workout.id = workoutEntry.workoutId
            JOIN exercise ON exercise.id = workoutEntry.exerciseId
            WHERE workoutSet.isDone AND workoutSet.type <> 'warmup' AND workout.endedAt IS NOT NULL AND workout.startedAt >= ?
            GROUP BY exercise.muscle
            """, arguments: [monday])
        // La rotation, en commençant par la prochaine séance.
        var routineIds = try Int64.fetchAll(db, sql: "SELECT id FROM routine WHERE isArchived = 0 ORDER BY sort, id")
        if let next = try nextRoutineId(db), let index = routineIds.firstIndex(of: next) {
            routineIds = Array(routineIds[index...] + routineIds[..<index])
        }
        let rotation = try routineIds.map { id in
            try setsByMuscle(db, sql: """
                SELECT exercise.muscle AS muscle, SUM(routineItem.sets) AS n
                FROM routineItem JOIN exercise ON exercise.id = routineItem.exerciseId
                WHERE routineItem.routineId = ? AND NOT exercise.isArchived GROUP BY exercise.muscle
                """, arguments: [id])
        }
        return try WeeklyVolume.gaps(done: done, workouts: workouts, days: days, rotation: rotation).map { gap in
            MissingSets(gap: gap, suggestions: try suggestions(for: gap.muscle, db))
        }
    }

    private static func setsByMuscle(_ db: Database, sql: String, arguments: StatementArguments) throws -> [Muscle: Int] {
        var counts: [Muscle: Int] = [:]
        for row in try Row.fetchAll(db, sql: sql, arguments: arguments) {
            if let muscle = Muscle(rawValue: row["muscle"]) { counts[muscle] = row["n"] }
        }
        return counts
    }

    private static func suggestions(for muscle: Muscle, _ db: Database) throws -> [Exercise] {
        try Exercise.fetchAll(db, sql: """
            SELECT exercise.* FROM exercise WHERE muscle = ? AND NOT isArchived
            ORDER BY (SELECT COUNT(*) FROM workoutEntry JOIN workout ON workout.id = workoutEntry.workoutId
                      WHERE workoutEntry.exerciseId = exercise.id AND workout.startedAt >= ?) DESC,
                     CASE level WHEN 'debutant' THEN 0 WHEN 'intermediaire' THEN 1 ELSE 2 END, name COLLATE NOCASE
            LIMIT 3
            """, arguments: [muscle.rawValue, Date.now.addingTimeInterval(-90 * 86_400)])
    }
}

/// La ligne de l'onglet Séance : les muscles en retard, et combien de séries. La lecture est tenue par l'écran
/// (`StartWorkoutView`) : une ligne vide ne serait plus prévenue d'un nouveau jour ou d'un nouvel objectif.
struct MissingSetsRow: View {
    let missing: [MissingSets]

    static func query() -> LiveQuery<[MissingSets]> {
        let days = ProfileStore.load().trainingDaysPerWeek
        return LiveQuery<[MissingSets]>([]) { db in try Queries.missingSets(days: days, db) }
    }

    var body: some View {
        NavigationLink { MissingSetsView(missing: missing) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text("Séries manquantes cette semaine").font(.subheadline.weight(.medium))
                Text(missing.map { "\($0.gap.muscle.label) \($0.gap.missing)" }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }
}

/// Le détail par muscle, les exercices proposés, et une séance de rattrapage toute prête.
struct MissingSetsView: View {
    @Environment(\.dismiss) private var dismiss
    let missing: [MissingSets]

    var body: some View {
        List {
            ForEach(missing) { item in
                Section {
                    ForEach(item.suggestions) { exercise in
                        NavigationLink { ExerciseDetailView(exercise: exercise) } label: { ExerciseRow(exercise: exercise) }
                    }
                } header: {
                    HStack {
                        Text(item.gap.muscle.label)
                        Spacer()
                        Text("\(item.gap.missing) séries à trouver").monospacedDigit()
                    }
                } footer: {
                    Text("\(item.gap.done) faites depuis lundi, \(item.gap.planned) prévues dans ta rotation, repère \(item.gap.target).")
                }
            }
            if !exerciseIds.isEmpty {
                Section {
                    Button { start() } label: { Label("Démarrer une séance de rattrapage", systemImage: "play.fill") }
                } footer: {
                    Text("Le premier exercice de chaque muscle, 3 séries chacun. Tu peux aussi ajouter une série aux séances déjà prévues.")
                }
            }
        }
        .navigationTitle("Séries manquantes")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var exerciseIds: [Int64] { missing.compactMap { $0.suggestions.first?.id } }

    private func start() {
        let ids = exerciseIds
        dismiss()
        attempt { try WorkoutService().startCatchUp(exerciseIds: ids) }
    }
}

extension WorkoutService {
    /// Une séance libre avec ces exercices. Si une séance est déjà en cours, elle reste telle quelle.
    func startCatchUp(exerciseIds: [Int64]) throws {
        guard try database.writer.read({ db in try Queries.activeWorkout(db) }) == nil else { return }
        let id = try start(routineId: nil)
        try database.writer.write { db in try db.execute(sql: "UPDATE workout SET name = ? WHERE id = ?", arguments: [String(localized: "Rattrapage"), id]) }
        for exerciseId in exerciseIds { try add(exerciseId: exerciseId, to: id) }
    }
}
