import Foundation
import GRDB
import FonteKit

/// Le bilan d'un mois : ce qui a été fait, comparé au mois d'avant, les muscles travaillés et les records.
struct MonthRecap: Equatable {
    struct MuscleSets: Equatable, Identifiable {
        let muscle: Muscle
        let sets: Int
        var id: Muscle { muscle }
    }

    var month: Date
    var figures = DashboardFigures.Week()
    /// Le mois d'avant ; pour le mois en cours, seulement jusqu'à la même date, sinon la comparaison serait faussée.
    var previous = DashboardFigures.Week()
    /// Les jours d'entraînement (début du jour).
    var days: Set<Date> = []
    /// Séries de travail par muscle, du plus travaillé au moins travaillé.
    var muscles: [MuscleSets] = []
    /// Le meilleur record de chaque exercice, le 1RM estimé le plus haut d'abord.
    var records: [RecentRecord] = []

    var isCurrent: Bool { Calendar.current.isDate(month, equalTo: .now, toGranularity: .month) }

    static func load(_ month: Date, _ db: Database) throws -> MonthRecap {
        let calendar = Calendar.current
        var recap = MonthRecap(month: month)
        guard let end = calendar.date(byAdding: .month, value: 1, to: month),
              let before = calendar.date(byAdding: .month, value: -1, to: month) else { return recap }
        let done = try details(from: month, to: end, db)
        recap.figures = figures(done)
        let sameDate = calendar.date(byAdding: .month, value: -1, to: .now) ?? month
        recap.previous = figures(try details(from: before, to: recap.isCurrent ? min(sameDate, month) : month, db))
        recap.days = Set(done.map { calendar.startOfDay(for: $0.workout.startedAt) })

        var sets: [Muscle: Int] = [:]
        for entry in done.flatMap(\.entries) {
            sets[entry.exercise.muscle, default: 0] += entry.doneSets.filter { $0.type.isWorking }.count
        }
        recap.muscles = sets.filter { $0.value > 0 && $0.key != .cardio && $0.key != .autre }
            .map { MuscleSets(muscle: $0.key, sets: $0.value) }
            .sorted { ($1.sets, $0.muscle.rawValue) < ($0.sets, $1.muscle.rawValue) }

        let records = try DashboardFigures.records(since: month, db).filter { $0.date < end }
        recap.records = Dictionary(grouping: records, by: \.exercise.id).values
            .compactMap { $0.max { $0.e1rm < $1.e1rm } }
            .sorted { $0.e1rm > $1.e1rm }
        return recap
    }

    private static func details(from start: Date, to end: Date, _ db: Database) throws -> [WorkoutDetail] {
        try Workout.filter(sql: "endedAt IS NOT NULL AND startedAt >= ? AND startedAt < ?", arguments: [start, end]).fetchAll(db)
            .map { try Queries.detail(of: $0, db, withHints: false) }
    }

    private static func figures(_ workouts: [WorkoutDetail]) -> DashboardFigures.Week {
        DashboardFigures.Week(
            workouts: workouts.count,
            sets: workouts.reduce(0) { $0 + $1.workingSetCount },
            volume: workouts.reduce(0) { $0 + $1.volume },
            minutes: Int(workouts.reduce(0) { $0 + $1.workout.duration } / 60)
        )
    }
}
