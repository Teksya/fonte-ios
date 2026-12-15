// Les vues du tableau de bord du site qui se calculent sur le téléphone (src/stats.ts) : stagnation et records récents.
import Foundation
import GRDB
import FonteKit

/// Un exercice qui stagne : le meilleur 1RM estimé des 3 dernières séances ne bat pas celui d'avant.
struct StalledExercise: Identifiable, Hashable {
    var exercise: Exercise
    var best: Double
    var recent: Double
    var sessions: Int
    var id: Int64? { exercise.id }
}

extension Queries {
    /// Comme `stalledExercises()` du site : au moins 5 séances, et les 3 dernières sans nouveau record de 1RM estimé.
    static func stalledExercises(_ db: Database) throws -> [StalledExercise] {
        let rows = try Row.fetchAll(db, sql: """
            SELECT workoutEntry.exerciseId AS exerciseId, workout.id AS workoutId, workoutSet.weight AS weight, workoutSet.reps AS reps,
                   workoutSet.type AS type
            FROM workoutSet JOIN workoutEntry ON workoutEntry.id = workoutSet.entryId JOIN workout ON workout.id = workoutEntry.workoutId
            WHERE workoutSet.isDone AND workout.endedAt IS NOT NULL AND workoutSet.weight > 0 AND workoutSet.reps > 0
            ORDER BY workout.startedAt
            """)
        // Le meilleur 1RM estimé de chaque séance, par exercice, dans l'ordre des séances.
        var perExercise: [Int64: [(workout: Int64, best: Double)]] = [:]
        for row in rows {
            let type = SetType(rawValue: row["type"] ?? "") ?? .normal
            guard type.isWorking else { continue }
            let exerciseId: Int64 = row["exerciseId"]
            let workoutId: Int64 = row["workoutId"]
            let e1rm = Training.e1rm(weight: row["weight"], reps: row["reps"])
            var list = perExercise[exerciseId, default: []]
            if let last = list.last, last.workout == workoutId {
                list[list.count - 1].best = max(last.best, e1rm)
            } else {
                list.append((workoutId, e1rm))
            }
            perExercise[exerciseId] = list
        }
        var out: [StalledExercise] = []
        for (exerciseId, history) in perExercise where history.count >= 5 {
            guard let exercise = try Exercise.fetchOne(db, key: exerciseId), exercise.kind.hasOneRepMax else { continue }
            let bestBefore = history.dropLast(3).map(\.best).max() ?? 0
            let bestRecent = history.suffix(3).map(\.best).max() ?? 0
            if bestRecent <= bestBefore {
                out.append(StalledExercise(exercise: exercise, best: bestBefore, recent: bestRecent, sessions: history.count))
            }
        }
        return out.sorted { $0.exercise.name.localizedCompare($1.exercise.name) == .orderedAscending }
    }
}
