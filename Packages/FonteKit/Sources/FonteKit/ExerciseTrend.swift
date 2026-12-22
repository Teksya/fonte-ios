// La progression d'un exercice, une valeur par jour : 1RM estimé, charge, volume ou répétitions.
import Foundation

public enum ExerciseMeasure: String, CaseIterable, Sendable, Identifiable {
    case e1rm, weight, volume, reps
    public var id: String { rawValue }

    /// Ce qui a un sens pour ce type d'exercice, le plus parlant d'abord. `weight` est l'aide pour l'assisté et la distance
    /// pour le cardio ; `reps` est en secondes pour une durée, en minutes pour le cardio.
    public static func available(for kind: ExerciseKind) -> [ExerciseMeasure] {
        switch kind {
        case .weight: [.e1rm, .weight, .volume]
        case .bodyweight: [.reps, .e1rm, .weight, .volume]
        case .assisted: [.weight, .reps]
        case .time: [.reps]
        case .cardio: [.weight, .reps]
        }
    }
}

public enum ExerciseTrend {
    /// Le meilleur de chaque jour (le total pour le volume), du plus ancien au plus récent. Les échauffements ne comptent pas.
    public static func points(_ sets: [DatedSet], measure: ExerciseMeasure, kind: ExerciseKind, calendar: Calendar = .current) -> [GoalPoint] {
        Dictionary(grouping: sets.filter { $0.type.isWorking && ($0.reps ?? 0) > 0 }) { calendar.startOfDay(for: $0.date) }
            .compactMap { day, sets -> GoalPoint? in
                let value: Double? = switch measure {
                case .e1rm: sets.map { Training.e1rm(weight: $0.weight ?? 0, reps: $0.reps ?? 0) }.max()
                // L'aide : moins il y en a, mieux c'est.
                case .weight: kind == .assisted ? sets.compactMap(\.weight).min() : sets.compactMap(\.weight).max()
                case .volume: sets.reduce(0) { $0 + Training.volume(kind: kind, weight: $1.weight, reps: $1.reps) }
                case .reps: sets.compactMap(\.reps).max().map { Double($0) }
                }
                // Une aide à 0 est une réussite ; ailleurs, 0 veut dire « rien de noté ».
                guard let value, value > 0 || (kind == .assisted && measure == .weight) else { return nil }
                return GoalPoint(date: day, value: value)
            }
            .sorted { $0.date < $1.date }
    }
}
