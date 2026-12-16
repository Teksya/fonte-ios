import Foundation
import GRDB
import FonteKit

// Les chiffres du tableau de bord du site (src/app/widgets/WeekStats.ts et RecordsTable.ts) qui manquaient à Progrès :
// la semaine d'avant pour comparer, le temps d'entraînement, les records des 30 derniers jours, la dernière pesée.

/// Une série qui a battu le meilleur 1RM estimé de son exercice.
struct RecentRecord: Identifiable, Hashable {
    let id: Int64
    let exercise: Exercise
    let weight: Double
    let reps: Int
    let e1rm: Double
    let date: Date
}

struct DashboardFigures: Equatable {
    struct Week: Equatable {
        var workouts = 0
        var sets = 0
        var volume = 0.0
        var minutes = 0
    }
    var week = Week()
    var previous = Week()
    var records: [RecentRecord] = []
    /// Les records battus depuis le 1er janvier, le plus récent d'abord.
    var yearRecords: [RecentRecord] = []
    /// Les deux dernières pesées, la plus récente d'abord.
    var weights: [Double] = []

    static func load(_ db: Database) throws -> DashboardFigures {
        var figures = DashboardFigures()
        let now = Date.now
        figures.week = try week(from: now.addingTimeInterval(-7 * 86_400), to: now, db)
        figures.previous = try week(from: now.addingTimeInterval(-14 * 86_400), to: now.addingTimeInterval(-7 * 86_400), db)
        // Un seul passage pour les deux listes (en janvier, les 30 jours débordent sur l'année d'avant).
        let month = now.addingTimeInterval(-30 * 86_400)
        let year = Calendar.current.dateInterval(of: .year, for: now)?.start ?? now
        let all = try records(since: min(month, year), db)
        figures.records = all.filter { $0.date >= month }
        figures.yearRecords = all.filter { $0.date >= year }
        figures.weights = try Double.fetchAll(db, sql: "SELECT weightKg FROM bodyMetric WHERE weightKg IS NOT NULL ORDER BY date DESC LIMIT 2")
        return figures
    }

    private static func week(from start: Date, to end: Date, _ db: Database) throws -> Week {
        let workouts = try Workout.filter(sql: "endedAt IS NOT NULL AND startedAt > ? AND startedAt <= ?", arguments: [start, end]).fetchAll(db)
        var week = Week(workouts: workouts.count)
        week.minutes = Int(workouts.reduce(0) { $0 + $1.duration } / 60)
        for workout in workouts {
            let detail = try Queries.detail(of: workout, db, withHints: false)
            week.sets += detail.workingSetCount
            week.volume += detail.volume
        }
        return week
    }

    /// Comme recentRecords() du site : chaque série de travail comparée au meilleur 1RM estimé d'avant elle.
    private static func records(since: Date, _ db: Database) throws -> [RecentRecord] {
        let exercises = Dictionary(uniqueKeysWithValues: try Exercise.fetchAll(db).compactMap { e in e.id.map { ($0, e) } })
        let rows = try Row.fetchAll(db, sql: """
            SELECT workoutSet.id AS id, workoutEntry.exerciseId AS exerciseId, workoutSet.weight AS weight, workoutSet.reps AS reps,
                   COALESCE(workoutSet.doneAt, workout.startedAt) AS at
            FROM workoutSet
            JOIN workoutEntry ON workoutEntry.id = workoutSet.entryId
            JOIN workout ON workout.id = workoutEntry.workoutId
            WHERE workoutSet.isDone = 1 AND workoutSet.type <> 'warmup' AND workout.endedAt IS NOT NULL
              AND workoutSet.weight > 0 AND workoutSet.reps > 0
            ORDER BY at, workoutSet.id
            """)
        var best: [Int64: Double] = [:]
        var records: [RecentRecord] = []
        for row in rows {
            let exerciseId: Int64 = row["exerciseId"]
            guard let exercise = exercises[exerciseId], exercise.kind != .cardio else { continue }
            let weight: Double = row["weight"], reps: Int = row["reps"], date: Date = row["at"]
            let e1rm = Training.e1rm(weight: weight, reps: reps)
            if let previous = best[exerciseId], e1rm > previous, date >= since {
                records.append(RecentRecord(id: row["id"], exercise: exercise, weight: weight, reps: reps, e1rm: e1rm, date: date))
            }
            best[exerciseId] = max(best[exerciseId] ?? 0, e1rm)
        }
        return records.reversed()
    }
}
