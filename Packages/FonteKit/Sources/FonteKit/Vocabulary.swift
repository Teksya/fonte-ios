// Le vocabulaire de l'app : mêmes clés que src/enums.ts du serveur, pour que la synchro n'ait rien à traduire.

public enum Muscle: String, CaseIterable, Codable, Sendable, Identifiable {
    case pectoraux, dos, epaules, biceps, triceps, avant_bras, quadriceps, ischios, fessiers, mollets, abdos, lombaires, cardio, autre
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .pectoraux: "Pectoraux"
        case .dos: "Dos"
        case .epaules: "Épaules"
        case .biceps: "Biceps"
        case .triceps: "Triceps"
        case .avant_bras: "Avant-bras"
        case .quadriceps: "Quadriceps"
        case .ischios: "Ischio-jambiers"
        case .fessiers: "Fessiers"
        case .mollets: "Mollets"
        case .abdos: "Abdominaux"
        case .lombaires: "Lombaires"
        case .cardio: "Cardio"
        case .autre: "Autre"
        }
    }
}

public enum Equipment: String, CaseIterable, Codable, Sendable, Identifiable {
    case barre, halteres, machine, poulie, poids_du_corps, kettlebell, autre
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .barre: "Barre"
        case .halteres: "Haltères"
        case .machine: "Machine"
        case .poulie: "Poulie"
        case .poids_du_corps: "Poids du corps"
        case .kettlebell: "Kettlebell"
        case .autre: "Autre"
        }
    }
    /// Symbole SF Symbols.
    public var symbol: String {
        switch self {
        case .barre: "figure.strengthtraining.traditional"
        case .halteres: "dumbbell"
        case .machine: "gearshape"
        case .poulie: "link"
        case .poids_du_corps: "figure.core.training"
        case .kettlebell: "scalemass"
        case .autre: "ellipsis"
        }
    }
}

/// Comment se mesure une série de l'exercice.
public enum ExerciseKind: String, CaseIterable, Codable, Sendable, Identifiable {
    /// Charge × répétitions.
    case weight
    /// Poids du corps : on note le lest (0 sans lest).
    case bodyweight
    /// Assisté : on note l'aide, moins c'est mieux.
    case assisted
    /// Durée : `reps` contient des secondes.
    case time
    /// Cardio : `weight` contient la distance (km), `reps` les minutes.
    case cardio

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .weight: "Charge × répétitions"
        case .bodyweight: "Poids du corps (+ lest)"
        case .assisted: "Assisté"
        case .time: "Durée"
        case .cardio: "Cardio"
        }
    }
    /// En-têtes des deux colonnes de saisie.
    public var columns: (weight: String?, reps: String) {
        switch self {
        case .weight: ("kg", "reps")
        case .bodyweight: ("+kg", "reps")
        case .assisted: ("−kg", "reps")
        case .time: (nil, "sec")
        case .cardio: ("km", "min")
        }
    }
    /// Un 1RM estimé n'a de sens que pour ces types.
    public var hasOneRepMax: Bool { self == .weight || self == .bodyweight }
}

public enum Level: String, CaseIterable, Codable, Sendable, Identifiable {
    case debutant, intermediaire, avance
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .debutant: "Débutant"
        case .intermediaire: "Intermédiaire"
        case .avance: "Avancé"
        }
    }
}

/// Type d'une série, comme Hevy et Strong.
public enum SetType: String, CaseIterable, Codable, Sendable, Identifiable {
    case normal, warmup, drop, failure
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .normal: "Normale"
        case .warmup: "Échauffement"
        case .drop: "Dégressive"
        case .failure: "Jusqu'à l'échec"
        }
    }
    /// La lettre affichée à la place du numéro de série.
    public var badge: String? {
        switch self {
        case .normal: nil
        case .warmup: "É"
        case .drop: "D"
        case .failure: "X"
        }
    }
    /// Les séries d'échauffement ne comptent ni dans les records, ni dans le volume, ni dans la progression.
    public var isWorking: Bool { self != .warmup }
}

/// Effort ressenti, de 6 à 10 par demi-points.
public enum RPE {
    public static let values: [Double] = [6, 7, 7.5, 8, 8.5, 9, 9.5, 10]
    public static func label(_ value: Double) -> String {
        switch value {
        case 6: "6 · facile"
        case 7: "7 · modéré"
        case 8: "8 · dur"
        case 9: "9 · très dur"
        case 10: "10 · maximum"
        default: Format.number(value)
        }
    }
    public static let help = "RPE = effort ressenti de 1 à 10. Compte les répétitions que tu aurais encore pu faire : 2 en réserve = RPE 8. Facultatif, mais ça aide à savoir quand alléger."
}
