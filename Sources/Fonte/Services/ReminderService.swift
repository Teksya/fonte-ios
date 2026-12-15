// Les rappels : repas (7 h 30, 13 h, 19 h…), eau, pesée du matin, protéines du soir, séance du jour.
// Ils sont recalculés à chaque ouverture de l'app et à chaque repas noté : un repas déjà noté ne sonne pas,
// et le rappel du soir dit combien de protéines il manque vraiment.
import Foundation
import GRDB
import UserNotifications
import FonteKit

struct ReminderSettings: Codable, Equatable {
    struct Time: Codable, Equatable, Hashable {
        var hour: Int
        var minute: Int
        var date: Date {
            get { Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now }
            set { let c = Calendar.current.dateComponents([.hour, .minute], from: newValue); hour = c.hour ?? hour; minute = c.minute ?? minute }
        }
        var label: String { String(format: "%d h %02d", hour, minute) }
    }

    struct MealReminder: Codable, Equatable, Identifiable {
        var meal: Meal
        var time: Time
        var enabled: Bool
        var id: Meal { meal }
    }

    var meals: [MealReminder] = [
        .init(meal: .petit_dejeuner, time: .init(hour: 7, minute: 30), enabled: true),
        .init(meal: .dejeuner, time: .init(hour: 13, minute: 0), enabled: true),
        .init(meal: .collation, time: .init(hour: 16, minute: 30), enabled: false),
        .init(meal: .diner, time: .init(hour: 19, minute: 0), enabled: true),
    ]
    var water = false
    /// Un rappel toutes les 2 heures entre ces deux heures.
    var waterFrom = 10
    var waterTo = 18
    var weighIn = true
    var weighInTime = Time(hour: 7, minute: 15)
    var protein = true
    var proteinTime = Time(hour: 20, minute: 30)
    var training = false
    var trainingTime = Time(hour: 18, minute: 0)
    /// Jours d'entraînement (1 = dimanche … 7 = samedi, comme Calendar).
    var trainingDays: Set<Int> = [2, 4, 6]

    private static let key = "reminders"
    static func load() -> ReminderSettings {
        guard let data = UserDefaults.standard.data(forKey: key), let value = try? JSONDecoder().decode(ReminderSettings.self, from: data) else {
            return ReminderSettings()
        }
        return value
    }
    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}

enum ReminderAction {
    static let logMeal = "LOG_MEAL"
    static let water250 = "WATER_250"
    static let water500 = "WATER_500"
    static let protein20 = "PROTEIN_20"
    static let weigh = "WEIGH"
    static let startWorkout = "START_WORKOUT"
}

enum ReminderService {
    private static let prefix = "fonte.reminder."
    /// iOS garde au plus 64 notifications en attente : on planifie les prochains jours seulement.
    private static let horizon = 5

    static func registerCategories() {
        let center = UNUserNotificationCenter.current()
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "MEAL", actions: [
                UNNotificationAction(identifier: ReminderAction.logMeal, title: "Noter", options: [.foreground]),
            ], intentIdentifiers: []),
            UNNotificationCategory(identifier: "WATER", actions: [
                UNNotificationAction(identifier: ReminderAction.water250, title: "+25 cl", options: []),
                UNNotificationAction(identifier: ReminderAction.water500, title: "+50 cl", options: []),
            ], intentIdentifiers: []),
            UNNotificationCategory(identifier: "PROTEIN", actions: [
                UNNotificationAction(identifier: ReminderAction.protein20, title: "+20 g de protéines", options: []),
                UNNotificationAction(identifier: ReminderAction.logMeal, title: "Noter un repas", options: [.foreground]),
            ], intentIdentifiers: []),
            UNNotificationCategory(identifier: "WEIGH", actions: [
                UNNotificationAction(identifier: ReminderAction.weigh, title: "Noter mon poids", options: [.foreground]),
            ], intentIdentifiers: []),
            UNNotificationCategory(identifier: "TRAINING", actions: [
                UNNotificationAction(identifier: ReminderAction.startWorkout, title: "Démarrer la séance", options: [.foreground]),
            ], intentIdentifiers: []),
        ])
    }

    /// Replanifie tous les rappels d'après les réglages et ce qui est déjà noté aujourd'hui.
    static func refresh() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)

        let settings = ReminderSettings.load()
        let calendar = Calendar.current
        let now = Date.now
        let todayKey = Day.key(now)
        let snapshot = try? await AppDatabase.shared.writer.read { db -> (day: NutritionDay, weighedToday: Bool, next: String?, workedOutToday: Bool) in
            let day = try NutritionDay.load(todayKey, db)
            let weighed = try Bool.fetchOne(db, sql: "SELECT COUNT(*) > 0 FROM bodyMetric WHERE weightKg IS NOT NULL AND date >= ?",
                                            arguments: [calendar.startOfDay(for: now)]) ?? false
            let next = try Queries.nextRoutineId(db).flatMap { try Routine.fetchOne(db, key: $0)?.name }
            let trained = try Bool.fetchOne(db, sql: "SELECT COUNT(*) > 0 FROM workout WHERE startedAt >= ?",
                                            arguments: [calendar.startOfDay(for: now)]) ?? false
            return (day, weighed, next, trained)
        }
        let needs = Nutrition.needs(profile: ProfileStore.load(), weightKg: snapshot?.day.weight)

        func schedule(_ id: String, _ category: String, _ title: String, _ body: String, day offset: Int, at time: ReminderSettings.Time, userInfo: [String: String] = [:]) {
            guard let dayDate = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)),
                  let fire = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: dayDate), fire > now else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            content.categoryIdentifier = category
            content.threadIdentifier = category
            content.userInfo = userInfo.merging(["day": Day.key(dayDate)]) { a, _ in a }
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            center.add(UNNotificationRequest(identifier: prefix + id + "." + Day.key(dayDate), content: content,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)))
        }

        for offset in 0..<horizon {
            let isToday = offset == 0
            // Repas : pas de rappel pour un repas déjà noté aujourd'hui.
            for reminder in settings.meals where reminder.enabled {
                if isToday, snapshot?.day.entries.contains(where: { $0.meal == reminder.meal }) == true { continue }
                schedule("meal.\(reminder.meal.rawValue)", "MEAL", reminder.meal.label, mealBody(reminder.meal, needs: needs),
                         day: offset, at: reminder.time, userInfo: ["meal": reminder.meal.rawValue])
            }
            // Pesée du matin.
            if settings.weighIn, !(isToday && snapshot?.weighedToday == true) {
                schedule("weigh", "WEIGH", "Pesée du matin", "À jeun, après les toilettes : c'est la mesure la plus fiable pour suivre ta tendance.",
                         day: offset, at: settings.weighInTime)
            }
            // Séance du jour.
            if settings.training, let dayDate = calendar.date(byAdding: .day, value: offset, to: now),
               settings.trainingDays.contains(calendar.component(.weekday, from: dayDate)), !(isToday && snapshot?.workedOutToday == true) {
                let name = snapshot?.next.map { "Séance du jour : \($0)" } ?? "C'est jour de séance"
                schedule("training", "TRAINING", name, "Ton programme t'attend, et le repos se compte tout seul.", day: offset, at: settings.trainingTime)
            }
        }
        // Eau : aujourd'hui et les 2 jours suivants, toutes les 2 heures.
        if settings.water {
            let goal = needs.waterL ?? 2
            for offset in 0..<3 {
                for hour in stride(from: settings.waterFrom, through: settings.waterTo, by: 2) {
                    let drunk = Double(snapshot?.day.waterMl ?? 0) / 1000
                    if offset == 0, drunk >= goal { break }
                    let body = offset == 0 ? "Tu en es à \(Format.number(drunk)) L sur \(Format.number(goal)) L." : "Objectif : \(Format.number(goal)) L aujourd'hui."
                    schedule("water.\(hour)", "WATER", "Un verre d'eau ?", body, day: offset, at: .init(hour: hour, minute: 0))
                }
            }
        }
        // Protéines du soir : seulement s'il en manque vraiment.
        if settings.protein {
            let eaten = snapshot?.day.totals.protein ?? 0
            let missing = needs.protein - eaten
            if missing >= 20 {
                schedule("protein", "PROTEIN", "Il te manque \(Int(missing)) g de protéines",
                         "Un skyr, un shaker ou des œufs avant la fin de la journée ? Objectif : \(Int(needs.protein)) g.", day: 0, at: settings.proteinTime)
            }
            for offset in 1..<horizon {
                schedule("protein", "PROTEIN", "Tes protéines du jour", "Vérifie ton total : objectif \(Int(needs.protein)) g.", day: offset, at: settings.proteinTime)
            }
        }
    }

    private static func mealBody(_ meal: Meal, needs: Needs) -> String {
        switch meal {
        case .petit_dejeuner: "Note ton petit-déj. Une source de protéines dès le matin aide à atteindre tes \(Int(needs.protein)) g."
        case .dejeuner: "Qu'est-ce que tu manges ce midi ? Ça prend 20 secondes à noter."
        case .collation: "Une collation ? Note-la, même petite : c'est souvent là que les calories se cachent."
        case .diner: "Note ton dîner pour boucler la journée."
        }
    }

    // MARK: Actions depuis la notification

    /// Les actions qui s'exécutent sans ouvrir l'app (eau, protéines).
    static func handleBackground(action: String, userInfo: [AnyHashable: Any]) async {
        let day = (userInfo["day"] as? String) ?? Day.key()
        switch action {
        case ReminderAction.water250: try? NutritionService().addWater(250, day: day)
        case ReminderAction.water500: try? NutritionService().addWater(500, day: day)
        case ReminderAction.protein20:
            try? NutritionService().logManual(label: "Protéines (depuis un rappel)", macros: Macros(protein: 20), meal: Meal.at(.now), day: day)
        default: break
        }
        await refresh()
    }
}
