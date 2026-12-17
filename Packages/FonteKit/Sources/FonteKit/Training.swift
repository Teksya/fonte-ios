// Les maths de la salle : 1RM estimé, disques, échauffement. Mêmes formules que src/gym.ts.
import Foundation

public enum Training {
    /// 1RM estimé (Epley). N'a de sens que jusqu'à ~12 reps, plafonné à 15.
    public static func e1rm(weight: Double, reps: Int) -> Double {
        guard weight > 0, reps > 0 else { return 0 }
        if reps == 1 { return weight }
        return ((weight * (1 + Double(min(reps, 15)) / 30)) * 10).rounded() / 10
    }

    /// Arrondi au pas le plus proche (0,5 kg par défaut).
    public static func round(_ value: Double, step: Double = 0.5) -> Double {
        (value / step).rounded() * step
    }

    /// Nombre de répétitions habituellement possibles à un pourcentage du 1RM (inverse d'Epley).
    public static func reps(atPercent percent: Double) -> Int {
        percent >= 100 ? 1 : max(1, Int((30 * (100 / percent - 1)).rounded()))
    }

    public static let standardPlates: [Double] = [25, 20, 15, 10, 5, 2.5, 1.25]

    /// Disques de chaque côté de la barre, ou nil si la charge ne se fait pas avec des disques standard.
    public static func plates(total: Double, bar: Double = 20, available: [Double] = standardPlates) -> [Double]? {
        var side = (total - bar) / 2
        guard side > 0 else { return nil }
        var out: [Double] = []
        for plate in available.sorted(by: >) {
            while side >= plate - 1e-9 { out.append(plate); side -= plate }
        }
        return side > 0.01 ? nil : out
    }

    /// Séries d'échauffement vers une charge de travail : 40 %, 60 %, 80 %, arrondis au pas de l'exercice.
    /// À la barre (`bar` donné), on commence par la barre à vide et rien ne descend sous elle. Aux haltères, à la machine
    /// ou à la poulie (`bar` nil), pas de barre à vide. Une charge trop légère pour trois paliers en garde un ou deux.
    public static func warmup(target: Double, bar: Double? = 20, step: Double = 2.5) -> [(weight: Double, reps: Int)] {
        let step = step > 0 ? step : 2.5
        let floor = bar ?? 0
        guard target > floor + step / 2 else { return [] }
        var sets: [(Double, Int)] = []
        if let bar, target > bar + step { sets.append((bar, 10)) }
        for (percent, reps) in [(0.4, 8), (0.6, 5), (0.8, 3)] {
            let weight = max(floor, round(target * percent, step: step))
            if weight > 0, weight > (sets.last?.0 ?? 0), weight < target { sets.append((weight, reps)) }
        }
        return sets
    }

    /// Volume d'une série (kg soulevés). Le cardio, la durée et l'assisté ne comptent pas.
    public static func volume(kind: ExerciseKind, weight: Double?, reps: Int?) -> Double {
        guard kind == .weight || kind == .bodyweight, let weight, let reps else { return 0 }
        return weight * Double(reps)
    }
}

/// Mise en forme à la française : virgule décimale, pas de zéro inutile.
public enum Format {
    public static func number(_ value: Double, maxDecimals: Int = 2) -> String {
        value.formatted(.number.precision(.fractionLength(0...maxDecimals)).locale(Locale(identifier: "fr_FR")))
    }

    public static func kg(_ value: Double?) -> String {
        guard let value else { return "—" }
        return "\(number(value)) kg"
    }

    public static func plates(_ plates: [Double]) -> String {
        plates.map { number($0) }.joined(separator: " + ")
    }

    /// « 1 h 05 », « 42 min », « 1:30 ».
    public static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let hours = total / 3600, minutes = (total % 3600) / 60
        if hours > 0 { return "\(hours) h \(String(format: "%02d", minutes))" }
        return "\(minutes) min"
    }

    public static func clock(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return "\(s / 60):\(String(format: "%02d", s % 60))"
    }

    /// Une série en texte : « 80 × 8 », « 45 s », « 5 km · 30 min ».
    public static func set(kind: ExerciseKind, weight: Double?, reps: Int?) -> String {
        let r = reps.map(String.init) ?? "—"
        switch kind {
        case .time: return "\(r) s"
        case .cardio: return (weight.map { "\(number($0)) km · " } ?? "") + "\(r) min"
        case .bodyweight: return (weight.flatMap { $0 > 0 ? "+\(number($0)) kg × " : nil } ?? "PC × ") + r
        case .assisted: return "−\(number(weight ?? 0)) kg × \(r)"
        case .weight: return "\(number(weight ?? 0)) × \(r)"
        }
    }
}
