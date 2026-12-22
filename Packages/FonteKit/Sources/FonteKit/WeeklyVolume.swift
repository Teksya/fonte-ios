// Les séries qui manquent cette semaine, muscle par muscle : ce qui est fait, plus ce que les séances prévues apporteront,
// face au repère de 10 séries de travail par semaine.

public struct MuscleGap: Sendable, Hashable, Identifiable {
    public var muscle: Muscle
    /// Séries de travail faites depuis lundi.
    public var done: Int
    /// Séries des séances encore prévues cette semaine.
    public var planned: Int
    public var target: Int
    public var missing: Int { max(0, target - done - planned) }
    public var id: Muscle { muscle }
}

public enum WeeklyVolume {
    /// Le bas du repère affiché partout (10 à 20 séries par muscle et par semaine).
    public static let target = 10
    /// En dessous de cet écart, on ne dit rien : une ou deux séries ne changent pas une semaine.
    public static let minimumGap = 3
    /// Les grands muscles seulement : bras, fessiers, mollets et lombaires travaillent déjà avec eux, sans être comptés.
    public static let muscles: [Muscle] = [.pectoraux, .dos, .epaules, .quadriceps, .ischios]

    /// Les muscles sous le repère, le plus en retard d'abord. `days` séances visées par semaine, `workouts` déjà faites ;
    /// `rotation` : les séries par muscle de chaque séance type, en commençant par la prochaine.
    public static func gaps(done: [Muscle: Int], workouts: Int, days: Int, rotation: [[Muscle: Int]]) -> [MuscleGap] {
        var planned: [Muscle: Int] = [:]
        if !rotation.isEmpty {
            for index in 0..<max(0, days - workouts) {
                planned.merge(rotation[index % rotation.count], uniquingKeysWith: +)
            }
        }
        return muscles.enumerated()
            .map { (order: $0.offset, gap: MuscleGap(muscle: $0.element, done: done[$0.element] ?? 0, planned: planned[$0.element] ?? 0, target: target)) }
            .filter { $0.gap.missing >= minimumGap }
            .sorted { ($1.gap.missing, $0.order) < ($0.gap.missing, $1.order) }
            .map(\.gap)
    }
}
