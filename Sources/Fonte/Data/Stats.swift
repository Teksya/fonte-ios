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

/// Une semaine d'entraînement (lundi → dimanche), pour la courbe des 12 dernières semaines.
struct TrainingWeek: Identifiable, Hashable {
    let start: Date
    var workouts = 0
    var sets = 0
    var volume = 0.0
    var id: Date { start }

    /// Le lundi de la semaine d'une date, à minuit.
    static func start(of date: Date) -> Date? {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        return calendar.dateInterval(of: .weekOfYear, for: date)?.start
    }
}

extension Queries {
    /// Les dernières semaines, de la plus ancienne à celle en cours, semaines vides comprises.
    static func trainingWeeks(_ count: Int, _ db: Database) throws -> [TrainingWeek] {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        guard let current = TrainingWeek.start(of: .now) else { return [] }
        var weeks: [TrainingWeek] = (0..<count).reversed().compactMap { offset in
            calendar.date(byAdding: .weekOfYear, value: -offset, to: current).map { TrainingWeek(start: $0) }
        }
        guard let first = weeks.first?.start else { return [] }
        let index = Dictionary(weeks.enumerated().map { ($0.element.start, $0.offset) }, uniquingKeysWith: { a, _ in a })

        let starts = try Date.fetchAll(db, sql: "SELECT startedAt FROM workout WHERE endedAt IS NOT NULL AND startedAt >= ?", arguments: [first])
        for date in starts {
            if let monday = TrainingWeek.start(of: date), let i = index[monday] { weeks[i].workouts += 1 }
        }
        let rows = try Row.fetchAll(db, sql: """
            SELECT workout.startedAt AS startedAt, exercise.kind AS kind, workoutSet.weight AS weight, workoutSet.reps AS reps
            FROM workoutSet JOIN workoutEntry ON workoutEntry.id = workoutSet.entryId JOIN workout ON workout.id = workoutEntry.workoutId
            JOIN exercise ON exercise.id = workoutEntry.exerciseId
            WHERE workoutSet.isDone AND workoutSet.type <> 'warmup' AND workout.endedAt IS NOT NULL AND workout.startedAt >= ?
            """, arguments: [first])
        for row in rows {
            let date: Date = row["startedAt"]
            guard let monday = TrainingWeek.start(of: date), let i = index[monday] else { continue }
            let kind = ExerciseKind(rawValue: row["kind"] ?? "") ?? .weight
            weeks[i].sets += 1
            weeks[i].volume += Training.volume(kind: kind, weight: row["weight"], reps: row["reps"])
        }
        return weeks
    }
}
