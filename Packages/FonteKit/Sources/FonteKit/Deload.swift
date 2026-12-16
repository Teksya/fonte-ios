// La périodisation simple : des cycles de N semaines de progression, puis une semaine de décharge planifiée
// (charges −10 % et une série de moins par exercice) pour récupérer avant de repartir. Les séances de décharge
// ne servent pas à proposer les charges suivantes : on repart de celles d'avant la décharge.
import Foundation

public enum Deload {
    /// Baisse de charge pendant la décharge.
    public static let loadFactor = 0.9

    /// La place d'une semaine dans le cycle : 1…`weeks` pour la progression, `weeks + 1` pour la décharge.
    /// `start` : n'importe quel jour de la première semaine du cycle (semaines du lundi au dimanche).
    public static func week(of date: Date, start: Date, weeks: Int, calendar: Calendar = .iso8601Local) -> Int {
        guard weeks > 0,
              let from = calendar.dateInterval(of: .weekOfYear, for: start)?.start,
              let to = calendar.dateInterval(of: .weekOfYear, for: date)?.start else { return 1 }
        let elapsed = calendar.dateComponents([.weekOfYear], from: from, to: to).weekOfYear ?? 0
        let length = weeks + 1
        return ((elapsed % length) + length) % length + 1
    }

    public static func isDeloadWeek(_ date: Date, start: Date, weeks: Int, calendar: Calendar = .iso8601Local) -> Bool {
        weeks > 0 && week(of: date, start: start, weeks: weeks, calendar: calendar) == weeks + 1
    }

    /// Une série de moins (au moins 2 si l'exercice en avait 2 ou plus).
    public static func sets(_ planned: Int) -> Int { planned > 2 ? planned - 1 : planned }

    /// La charge proposée, allégée pour la décharge. Assisté, durée et cardio : inchangés (une série de moins suffit).
    public static func lighten(_ suggestion: Suggestion?, kind: ExerciseKind) -> Suggestion? {
        guard var suggestion else { return nil }
        guard kind == .weight || kind == .bodyweight, let weight = suggestion.weight, weight > 0 else {
            suggestion.text = "Semaine de décharge : une série de moins, loin de l'échec. " + suggestion.text
            return suggestion
        }
        let light = Training.round(weight * loadFactor, step: 0.25)
        suggestion.weight = light
        suggestion.text = "Semaine de décharge : \(Format.number(light)) kg (−10 % sur \(Format.number(weight)) kg) et une série de moins, loin de l'échec. La progression reprend la semaine suivante."
        return suggestion
    }
}

extension Calendar {
    /// Semaines du lundi au dimanche, dans le fuseau du téléphone.
    public static var iso8601Local: Calendar {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        return calendar
    }
}
