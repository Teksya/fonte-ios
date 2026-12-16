// Les records d'un exercice, comme Strong et Hevy : 1RM estimé, charge max, meilleur volume de série,
// et le record de charge pour chaque nombre de reps.
import Foundation

public struct DatedSet: Sendable, Hashable {
    public var date: Date
    public var weight: Double?
    public var reps: Int?
    public var type: SetType
    public init(date: Date, weight: Double?, reps: Int?, type: SetType = .normal) {
        self.date = date; self.weight = weight; self.reps = reps; self.type = type
    }
}

public enum RecordKind: String, Sendable, Hashable, CaseIterable {
    case e1rm, weight, setVolume, reps
    public var label: String {
        switch self {
        case .e1rm: "1RM estimé"
        case .weight: "Charge max"
        case .setVolume: "Meilleure série (volume)"
        case .reps: "Record pour ce nombre de reps"
        }
    }
}

public struct PersonalRecords: Sendable, Hashable {
    public var e1rm: Double = 0
    public var weight: Double = 0
    public var setVolume: Double = 0
    /// Charge max pour 1, 2, 3… reps.
    public var byReps: [Int: Double] = [:]

    public init() {}

    /// Les records d'une liste de séries de travail.
    public init(sets: [DatedSet]) {
        self.init()
        for set in sets { _ = absorb(set) }
    }

    /// Ajoute une série et renvoie les records qu'elle bat (vide si aucun, ou si c'est la toute première).
    @discardableResult
    public mutating func absorb(_ set: DatedSet) -> [RecordKind] {
        guard set.type.isWorking, let weight = set.weight, let reps = set.reps, weight > 0, reps > 0 else { return [] }
        let first = e1rm == 0
        var beaten: [RecordKind] = []
        let estimate = Training.e1rm(weight: weight, reps: reps)
        if estimate > e1rm { e1rm = estimate; beaten.append(.e1rm) }
        if weight > self.weight { self.weight = weight; beaten.append(.weight) }
        let volume = weight * Double(reps)
        if volume > setVolume { setVolume = volume; beaten.append(.setVolume) }
        // Record pour ce nombre de reps : seulement s'il en existait un, et si la charge max n'est pas déjà battue
        // (elle le contient), pour ne pas fêter une première série à 3 reps plus légère que les autres.
        if let previous = byReps[reps], weight > previous, !beaten.contains(.weight) { beaten.append(.reps) }
        if weight > (byReps[reps] ?? 0) { byReps[reps] = weight }
        return first ? [] : beaten
    }
}
