// Les objectifs : où on en est, et quand on y sera au rythme actuel. Les chiffres viennent du calcul, jamais de l'IA.
import Foundation

/// Une valeur datée (1RM estimé d'une séance, pesée…).
public struct GoalPoint: Sendable, Hashable {
    public var date: Date
    public var value: Double
    public init(date: Date, value: Double) { self.date = date; self.value = value }
}

public enum Goals {
    /// La part du chemin faite entre le départ et la cible, de 0 à 1. Marche dans les deux sens (perdre ou prendre).
    public static func progress(start: Double, current: Double, target: Double) -> Double {
        let way = target - start
        guard abs(way) > 0.0001 else { return reached(start: start, current: current, target: target) ? 1 : 0 }
        return min(1, max(0, (current - start) / way))
    }

    /// La cible est atteinte, dans le sens du départ : au-dessus si on monte, au-dessous si on descend.
    public static func reached(start: Double, current: Double, target: Double) -> Bool {
        target >= start ? current >= target - 0.0001 : current <= target + 0.0001
    }

    /// La date à laquelle la droite de tendance des 12 dernières semaines touche la cible. Nil si on ne peut pas le dire :
    /// moins de 4 valeurs, moins de 3 semaines de recul, un rythme nul ou dans le mauvais sens, ou plus d'un an.
    public static func projection(_ points: [GoalPoint], target: Double, now: Date = .now) -> Date? {
        let day = 86_400.0
        let recent = points.filter { $0.date <= now && $0.date >= now.addingTimeInterval(-84 * day) }
        guard recent.count >= 4, let first = recent.map(\.date).min(), let last = recent.map(\.date).max(),
              last.timeIntervalSince(first) >= 21 * day else { return nil }
        // Moindres carrés, en jours avant aujourd'hui : l'ordonnée à l'origine est la valeur d'aujourd'hui.
        let n = Double(recent.count)
        let xs = recent.map { $0.date.timeIntervalSince(now) / day }
        let ys = recent.map(\.value)
        let meanX = xs.reduce(0, +) / n, meanY = ys.reduce(0, +) / n
        let spread = xs.reduce(0) { $0 + ($1 - meanX) * ($1 - meanX) }
        guard spread > 0 else { return nil }
        let slope = zip(xs, ys).reduce(0) { $0 + ($1.0 - meanX) * ($1.1 - meanY) } / spread
        let today = meanY - slope * meanX
        guard abs(slope) > 0.0001 else { return nil }
        let days = (target - today) / slope
        guard days > 0, days <= 365 else { return nil }
        return now.addingTimeInterval(days * day)
    }
}
