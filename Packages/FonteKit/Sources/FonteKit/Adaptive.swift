// La dépense réelle, mesurée plutôt que devinée (comme MacroFactor) : ce que tu manges en moyenne,
// corrigé de ce que fait vraiment ton poids. Les formules (Mifflin-St Jeor) se trompent souvent de 10 à 20 % ;
// après 2 à 3 semaines de journal et de pesées, cette estimation est plus juste.
import Foundation

public struct DailyIntake: Sendable, Hashable {
    public var day: Date
    public var kcal: Double
    public init(day: Date, kcal: Double) { self.day = day; self.kcal = kcal }
}

public struct WeighIn: Sendable, Hashable {
    public var date: Date
    public var kg: Double
    public init(date: Date, kg: Double) { self.date = date; self.kg = kg }
}

public struct AdaptiveEstimate: Sendable, Hashable {
    /// Dépense de maintien estimée (kcal par jour).
    public var maintenance: Double
    /// Moyenne mangée sur la période (jours notés seulement).
    public var averageIntake: Double
    /// Évolution du poids, en kg par semaine (tendance lissée).
    public var weeklyChange: Double
    public var loggedDays: Int
    public var periodDays: Int
}

public enum Adaptive {
    /// kcal stockées ou perdues par kg de poids du corps (mélange gras et maigre).
    public static let kcalPerKg = 7700.0

    /// Tendance du poids : moyenne mobile exponentielle (lisse l'eau, le sel, le transit).
    public static func trend(_ weighIns: [WeighIn], smoothing: Double = 0.1) -> [WeighIn] {
        var out: [WeighIn] = []
        for w in weighIns.sorted(by: { $0.date < $1.date }) {
            let previous = out.last?.kg ?? w.kg
            out.append(WeighIn(date: w.date, kg: previous + smoothing * (w.kg - previous)))
        }
        return out
    }

    /// Estimation sur les `days` derniers jours. Nil s'il n'y a pas assez de données :
    /// au moins 10 jours notés (avec plus de 800 kcal, sinon c'est un jour oublié) et des pesées sur au moins 10 jours d'écart.
    public static func estimate(intakes: [DailyIntake], weighIns: [WeighIn], days: Int = 21, now: Date = .now) -> AdaptiveEstimate? {
        let start = now.addingTimeInterval(-Double(days) * 86_400)
        let logged = intakes.filter { $0.day >= start && $0.day <= now && $0.kcal > 800 }
        guard logged.count >= 10 else { return nil }
        // La tendance part de plus loin, pour être déjà stable au début de la période.
        let smoothed = trend(weighIns.filter { $0.date >= start.addingTimeInterval(-14 * 86_400) && $0.date <= now })
        let inPeriod = smoothed.filter { $0.date >= start }
        guard let first = inPeriod.first, let last = inPeriod.last else { return nil }
        let span = last.date.timeIntervalSince(first.date) / 86_400
        guard span >= 10 else { return nil }
        let perDay = (last.kg - first.kg) / span
        let average = logged.map(\.kcal).reduce(0, +) / Double(logged.count)
        let maintenance = average - perDay * kcalPerKg
        return AdaptiveEstimate(maintenance: (maintenance / 10).rounded() * 10, averageIntake: average.rounded(),
                                weeklyChange: (perDay * 7 * 100).rounded() / 100, loggedDays: logged.count, periodDays: days)
    }
}
