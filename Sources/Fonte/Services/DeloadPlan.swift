// Le réglage de la périodisation : une semaine de décharge toutes les N semaines (Plus > Séance).
import Foundation
import FonteKit

enum DeloadPlan {
    static let weeksKey = "deloadEvery"
    static let startKey = "deloadStart"

    /// Semaines de progression avant la décharge, 0 : pas de décharge planifiée.
    static var weeks: Int { UserDefaults.standard.integer(forKey: weeksKey) }
    static var start: Date { UserDefaults.standard.object(forKey: startKey) as? Date ?? .now }

    static func isDeloadWeek(_ date: Date = .now) -> Bool { Deload.isDeloadWeek(date, start: start, weeks: weeks) }
    static func week(_ date: Date = .now) -> Int { Deload.week(of: date, start: start, weeks: weeks) }

    /// Le cycle repart de cette semaine (semaine 1).
    static func restart() { UserDefaults.standard.set(Date.now, forKey: startKey) }

    /// Cette semaine devient la semaine de décharge, et le cycle suivant part de la semaine prochaine.
    static func deloadThisWeek() {
        let back = Calendar.iso8601Local.date(byAdding: .weekOfYear, value: -max(weeks, 1), to: .now) ?? .now
        UserDefaults.standard.set(back, forKey: startKey)
    }
}
