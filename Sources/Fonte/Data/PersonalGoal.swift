// Les objectifs chiffrés : une charge sur un exercice, ou un poids de corps. Ils restent sur le téléphone.
import Foundation
import GRDB
import FonteKit

struct PersonalGoal: Record {
    enum Kind: String, Codable, Hashable { case lift, bodyWeight }

    var id: Int64?
    var uuid = UUID()
    var kind: Kind
    /// L'exercice visé (objectif de charge).
    var exerciseId: Int64?
    /// 1RM estimé ou poids de corps à atteindre, en kg.
    var target: Double
    /// La valeur au moment où l'objectif a été fixé : le départ de la barre de progression.
    var start: Double
    var createdAt = Date.now
    static let databaseTableName = "goal"
}

/// Un objectif et où on en est.
struct GoalStatus: Identifiable, Hashable {
    var goal: PersonalGoal
    var exercise: Exercise?
    /// Meilleur 1RM estimé des 3 derniers jours où l'exercice a été fait, ou poids moyen des 7 derniers jours de pesée.
    var current: Double?
    /// Le meilleur depuis que l'objectif est fixé : une charge atteinte une fois reste atteinte.
    var best: Double?
    var points: [GoalPoint]
    var id: Int64? { goal.id }

    var isReached: Bool {
        guard let value = goal.kind == .lift ? best : current else { return false }
        return Goals.reached(start: goal.start, current: value, target: goal.target)
    }

    var progress: Double {
        if isReached { return 1 }
        return current.map { Goals.progress(start: goal.start, current: $0, target: goal.target) } ?? 0
    }

    /// Quand l'objectif sera atteint au rythme actuel, si on peut le dire.
    var projection: Date? { isReached ? nil : Goals.projection(points, target: goal.target) }
}

extension Queries {
    static func goals(_ db: Database) throws -> [GoalStatus] {
        try PersonalGoal.order(sql: "createdAt, id").fetchAll(db).map { goal -> GoalStatus in
            switch goal.kind {
            case .lift:
                let exercise = try goal.exerciseId.flatMap { try Exercise.fetchOne(db, key: $0) }
                let points = try goal.exerciseId.map { try liftPoints(exerciseId: $0, db) } ?? []
                return GoalStatus(goal: goal, exercise: exercise, current: liftValue(points),
                                  best: points.filter { $0.date >= Calendar.current.startOfDay(for: goal.createdAt) }.map(\.value).max(), points: points)
            case .bodyWeight:
                let points = try weightPoints(db)
                return GoalStatus(goal: goal, exercise: nil, current: weightValue(points), best: nil, points: points)
            }
        }
    }

    /// Meilleur 1RM estimé de chaque jour, du plus ancien au plus récent.
    static func liftPoints(exerciseId: Int64, _ db: Database) throws -> [GoalPoint] {
        // Un exercice créé dans cette liste, ou modifié depuis, peut ne pas avoir de 1RM : ses reps sont des minutes ou des secondes.
        guard try Exercise.fetchOne(db, key: exerciseId)?.kind.hasOneRepMax == true else { return [] }
        let sets = try history(exerciseId: exerciseId, db).filter { $0.type.isWorking }
        return Dictionary(grouping: sets) { Calendar.current.startOfDay(for: $0.date) }
            .map { day, sets in GoalPoint(date: day, value: sets.map { Training.e1rm(weight: $0.weight ?? 0, reps: $0.reps ?? 0) }.max() ?? 0) }
            .filter { $0.value > 0 }
            .sorted { $0.date < $1.date }
    }

    static func liftValue(_ points: [GoalPoint]) -> Double? { points.suffix(3).map(\.value).max() }

    /// Les pesées, de la plus ancienne à la plus récente.
    static func weightPoints(_ db: Database) throws -> [GoalPoint] {
        try Row.fetchAll(db, sql: "SELECT date, weightKg FROM bodyMetric WHERE weightKg IS NOT NULL ORDER BY date")
            .map { GoalPoint(date: $0["date"], value: $0["weightKg"]) }
    }

    /// Moyenne des pesées de la dernière semaine pesée : lisse l'eau et le sel.
    static func weightValue(_ points: [GoalPoint]) -> Double? {
        guard let last = points.last else { return nil }
        let recent = points.filter { $0.date > last.date.addingTimeInterval(-7 * 86_400) }
        return recent.map(\.value).reduce(0, +) / Double(recent.count)
    }
}
