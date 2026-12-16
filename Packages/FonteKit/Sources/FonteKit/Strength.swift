// Le niveau de force sur les cinq grands mouvements à la barre : le 1RM estimé divisé par le poids du corps,
// comparé à des seuils (débutant → élite). Seuils arrondis, dans la lignée des standards publiés (Strength Level,
// ExRx) pour des pratiquants adultes : un repère pour se situer, pas une vérité.
import Foundation

public enum StrengthLevel: Int, CaseIterable, Sendable, Comparable {
    case debutant, novice, intermediaire, avance, elite

    public var label: String {
        switch self {
        case .debutant: "Débutant"
        case .novice: "Novice"
        case .intermediaire: "Intermédiaire"
        case .avance: "Avancé"
        case .elite: "Élite"
        }
    }

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

public enum Strength {
    /// Le nom de l'exercice dans le catalogue, et le rapport 1RM / poids du corps où commence chaque niveau.
    public struct Lift: Sendable {
        public let exercise: String
        public let men: [Double]
        public let women: [Double]
    }

    public static let lifts: [Lift] = [
        Lift(exercise: "Squat", men: [0.75, 1.25, 1.5, 2.25, 2.75], women: [0.5, 0.75, 1.25, 1.5, 2.0]),
        Lift(exercise: "Développé couché", men: [0.5, 0.75, 1.25, 1.75, 2.0], women: [0.25, 0.5, 0.75, 1.0, 1.5]),
        Lift(exercise: "Soulevé de terre", men: [1.0, 1.5, 2.0, 2.5, 3.0], women: [0.5, 1.0, 1.25, 1.75, 2.5]),
        Lift(exercise: "Développé militaire", men: [0.35, 0.55, 0.8, 1.1, 1.4], women: [0.2, 0.35, 0.5, 0.75, 1.0]),
        Lift(exercise: "Rowing barre", men: [0.5, 0.75, 1.0, 1.5, 1.75], women: [0.25, 0.4, 0.65, 0.9, 1.2]),
    ]

    public struct Result: Sendable, Equatable {
        public let ratio: Double
        public let level: StrengthLevel
        /// Le niveau suivant et la charge (1RM) qui l'atteint, nil à l'élite.
        public let next: (level: StrengthLevel, oneRepMax: Double)?
        /// Le chemin fait vers le niveau suivant, de 0 à 1 (1 à l'élite).
        public let progress: Double

        public static func == (a: Result, b: Result) -> Bool {
            a.ratio == b.ratio && a.level == b.level && a.progress == b.progress && a.next?.level == b.next?.level && a.next?.oneRepMax == b.next?.oneRepMax
        }
    }

    /// Le niveau d'un 1RM estimé. Sans sexe précisé, les seuils des hommes.
    public static func level(_ lift: Lift, oneRepMax: Double, bodyWeight: Double, sex: Sex?) -> Result? {
        guard oneRepMax > 0, bodyWeight > 0 else { return nil }
        let thresholds = sex == .femme ? lift.women : lift.men
        let ratio = oneRepMax / bodyWeight
        let index = thresholds.lastIndex { ratio >= $0 } ?? 0
        let level = StrengthLevel(rawValue: index) ?? .debutant
        guard index + 1 < thresholds.count, let nextLevel = StrengthLevel(rawValue: index + 1) else {
            return Result(ratio: ratio, level: level, next: nil, progress: 1)
        }
        // Sous le seuil du débutant, le chemin part de zéro.
        let from = ratio >= thresholds[index] ? thresholds[index] : 0
        let to = thresholds[index + 1]
        let progress = min(1, max(0, (ratio - from) / (to - from)))
        return Result(ratio: ratio, level: level, next: (nextLevel, Training.round(to * bodyWeight, step: 2.5)), progress: progress)
    }
}
