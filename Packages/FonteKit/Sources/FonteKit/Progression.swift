// La charge proposée pour la prochaine fois : double progression, comme suggest() de src/session.ts.

/// Une série déjà faite, sans dépendre de la base de données.
public struct SetRecord: Sendable, Hashable {
    public var weight: Double?
    public var reps: Int?
    public var rpe: Double?
    public var type: SetType

    public init(weight: Double?, reps: Int?, rpe: Double? = nil, type: SetType = .normal) {
        self.weight = weight; self.reps = reps; self.rpe = rpe; self.type = type
    }
}

public struct Suggestion: Sendable, Hashable {
    public var weight: Double?
    public var reps: Int
    /// L'explication, montrée telle quelle : les chiffres viennent du code, jamais de l'IA.
    public var text: String
}

public enum Progression {
    /// Toutes les séries de travail en haut de la fourchette (et pas à l'échec) : on monte la charge.
    /// Sinon, même charge et une rep de plus.
    public static func suggest(kind: ExerciseKind, increment: Double, repMin: Int, repMax: Int, previous: [SetRecord]) -> Suggestion? {
        let work = previous.filter { $0.type.isWorking && $0.reps != nil }
        guard let last = work.last else { return nil }

        switch kind {
        case .cardio:
            let km = last.weight ?? 0, minutes = last.reps ?? 0
            let distance = km > 0 ? "\(Format.number(km)) km en " : ""
            return Suggestion(weight: last.weight, reps: minutes,
                              text: "Dernière fois : \(distance)\(minutes) min. Fais un peu plus long, ou la même durée un peu plus vite.")
        case .time:
            let best = work.compactMap(\.reps).max() ?? 0
            return Suggestion(weight: nil, reps: best + 5, text: "Vise \(best + 5) s (dernière fois \(best) s).")
        case .assisted:
            // Moins d'aide = progrès : on retire un cran quand le haut de la fourchette est atteint partout.
            let least = work.map { $0.weight ?? 0 }.min() ?? 0
            let atLeast = work.filter { ($0.weight ?? 0) == least }
            if atLeast.allSatisfy({ ($0.reps ?? 0) >= repMax }), least > 0 {
                let weight = max(0, Training.round(least - max(increment, 2.5), step: 0.25))
                return Suggestion(weight: weight, reps: repMin,
                                  text: "Toutes tes séries avec \(Format.number(least)) kg d'aide ont atteint \(repMax) reps : passe à \(Format.number(weight)) kg d'aide.")
            }
            let reps = min(repMax, (atLeast.compactMap(\.reps).min() ?? repMin) + 1)
            return Suggestion(weight: least, reps: reps, text: "Garde \(Format.number(least)) kg d'aide et vise \(reps) reps (fourchette \(repMin)–\(repMax)).")
        case .weight, .bodyweight:
            let top = work.map { $0.weight ?? 0 }.max() ?? 0
            let atTop = work.filter { ($0.weight ?? 0) == top }
            let allAtMax = atTop.allSatisfy { ($0.reps ?? 0) >= repMax }
            let tooHard = atTop.contains { ($0.rpe ?? 0) >= 9.5 || $0.type == .failure }
            if allAtMax, !tooHard, increment > 0 {
                let weight = Training.round(top + increment, step: 0.25)
                return Suggestion(weight: weight, reps: repMin,
                                  text: "Toutes tes séries à \(Format.number(top)) kg ont atteint \(repMax) reps : passe à \(Format.number(weight)) kg × \(repMin).")
            }
            let minReps = atTop.compactMap(\.reps).min() ?? repMin
            let reps = min(repMax, minReps + 1)
            return Suggestion(weight: top, reps: reps,
                              text: "Reste à \(Format.number(top)) kg et vise \(reps) reps sur chaque série (fourchette \(repMin)–\(repMax)).")
        }
    }
}
