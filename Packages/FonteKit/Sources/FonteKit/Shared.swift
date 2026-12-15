// Ce que l'app partage avec ses widgets (groupe d'apps) et avec l'Apple Watch (WatchConnectivity).
import Foundation

/// Le résumé du jour que l'app écrit pour les widgets. Les chiffres viennent de l'app : les widgets ne calculent rien.
public struct WidgetSnapshot: Codable, Hashable, Sendable {
    public static let appGroup = "group.fr.fonte.app"
    private static let key = "widgetSnapshot"

    /// Jour local « 2026-12-15 » : un résumé d'hier ne s'affiche pas comme celui d'aujourd'hui.
    public var day: String
    public var nextRoutine: String?
    /// Nom de la séance en cours, s'il y en a une.
    public var workoutInProgress: String?
    public var workoutsThisWeek: Int
    public var kcal: Double
    public var kcalTarget: Double?
    public var protein: Double
    public var proteinTarget: Double
    public var waterMl: Int
    public var waterTargetMl: Int?

    public init(day: String, nextRoutine: String?, workoutInProgress: String?, workoutsThisWeek: Int, kcal: Double, kcalTarget: Double?,
                protein: Double, proteinTarget: Double, waterMl: Int, waterTargetMl: Int?) {
        self.day = day; self.nextRoutine = nextRoutine; self.workoutInProgress = workoutInProgress; self.workoutsThisWeek = workoutsThisWeek
        self.kcal = kcal; self.kcalTarget = kcalTarget; self.protein = protein; self.proteinTarget = proteinTarget
        self.waterMl = waterMl; self.waterTargetMl = waterTargetMl
    }

    public static let placeholder = WidgetSnapshot(day: "", nextRoutine: "Push", workoutInProgress: nil, workoutsThisWeek: 2, kcal: 1450,
                                                   kcalTarget: 2400, protein: 96, proteinTarget: 150, waterMl: 1250, waterTargetMl: 2500)

    private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    public static func load() -> WidgetSnapshot? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    public func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        Self.defaults?.set(data, forKey: Self.key)
    }
}

/// La séance vue par la montre : l'iPhone envoie des textes prêts à afficher, la montre renvoie des actions.
public struct WatchState: Codable, Hashable, Sendable {
    public var workout: String?
    public var startedAt: Date?
    /// L'exercice et la série à faire maintenant (ou après le repos).
    public var exercise: String?
    public var setLabel: String?
    public var target: String?
    public var canCompleteSet: Bool
    public var restEndsAt: Date?
    public var restSeconds: Int
    public var doneSets: Int
    public var nextRoutine: String?
    /// La montre fait vibrer la fin du repos (réglage des bips de l'iPhone).
    public var restAlerts: Bool

    public init(workout: String? = nil, startedAt: Date? = nil, exercise: String? = nil, setLabel: String? = nil, target: String? = nil,
                canCompleteSet: Bool = false, restEndsAt: Date? = nil, restSeconds: Int = 0, doneSets: Int = 0, nextRoutine: String? = nil,
                restAlerts: Bool = true) {
        self.workout = workout; self.startedAt = startedAt; self.exercise = exercise; self.setLabel = setLabel; self.target = target
        self.canCompleteSet = canCompleteSet; self.restEndsAt = restEndsAt; self.restSeconds = restSeconds; self.doneSets = doneSets
        self.nextRoutine = nextRoutine; self.restAlerts = restAlerts
    }

    /// Les clés des messages entre l'iPhone et la montre.
    public static let contextKey = "state"
    public static let actionKey = "action"
}

/// Ce que la montre demande à l'iPhone.
public enum WatchAction: String, Codable, Sendable {
    case startWorkout, setDone, addTime, skipRest
    /// La montre a lancé (ou arrêté) sa séance d'entraînement Apple : l'iPhone n'en enregistre pas une deuxième.
    case watchSessionStarted, watchSessionEnded
}

extension WidgetSnapshot {
    /// Jour local « 2026-12-15 », comme `Day.key` de l'app.
    public static func dayKey(_ date: Date = .now) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

/// Les boutons du repos (Live Activity, montre).
public enum RestAction: Sendable {
    case addTime, skip, setDone
}
