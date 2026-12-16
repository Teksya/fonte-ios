// Les rappels : une liste libre, entièrement modifiable dans l'app (Plus › Rappels).
// Chacun a un type (repas, protéines, eau, pesée, séance, ou perso), un titre et un texte à soi, une heure, des jours.
// Les types « intelligents » se taisent quand c'est déjà fait (repas noté, pesée faite, objectif d'eau atteint…).
// Tout est recalculé à chaque ouverture de l'app et à chaque repas noté.
import Foundation
import GRDB
import UserNotifications
import FonteKit

struct ReminderTime: Codable, Equatable, Hashable {
    var hour: Int
    var minute: Int
    var date: Date {
        get { Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now }
        set { let c = Calendar.current.dateComponents([.hour, .minute], from: newValue); hour = c.hour ?? hour; minute = c.minute ?? minute }
    }
    var label: String { minute == 0 ? "\(hour) h" : String(format: "%d h %02d", hour, minute) }
}

struct Reminder: Codable, Equatable, Identifiable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case meal, protein, water, weighIn, training, custom
        var id: String { rawValue }
        var label: String {
            switch self {
            case .meal: String(localized: "Repas")
            case .protein: String(localized: "Protéines")
            case .water: String(localized: "Eau")
            case .weighIn: String(localized: "Pesée")
            case .training: String(localized: "Séance")
            case .custom: String(localized: "Perso")
            }
        }
        var symbol: String {
            switch self {
            case .meal: "fork.knife"
            case .protein: "bolt.fill"
            case .water: "drop.fill"
            case .weighIn: "scalemass"
            case .training: "figure.strengthtraining.traditional"
            case .custom: "bell"
            }
        }
        /// Quand ce type se tait tout seul.
        var smartRule: String? {
            switch self {
            case .meal: String(localized: "Ne sonne pas si ce repas est déjà noté. « Noter » ouvre directement ce repas.")
            case .protein: String(localized: "Ne sonne que s'il te manque au moins 20 g, et dit combien. « +20 g » depuis la notification.")
            case .water: String(localized: "S'arrête quand ton objectif d'eau est atteint. +25 cl ou +50 cl sans ouvrir l'app.")
            case .weighIn: String(localized: "Ne sonne pas si tu t'es déjà pesé aujourd'hui.")
            case .training: String(localized: "Dit quelle séance de ta rotation t'attend, et se tait si tu t'es déjà entraîné. « Démarrer » lance la séance.")
            case .custom: nil
            }
        }
    }

    var id = UUID()
    var kind: Kind
    /// Pour un rappel de repas : lequel.
    var meal: Meal?
    /// Titre et texte à soi (vides : le texte de Fonte, souvent calculé, comme les protéines qui manquent).
    var title: String = ""
    var message: String = ""
    var time: ReminderTime
    /// Jours (1 = dimanche … 7 = samedi). Vide : tous les jours.
    var days: Set<Int> = []
    /// Répéter toutes les N heures jusqu'à `until` (pour l'eau surtout).
    var everyHours: Int?
    var until: Int = 20
    var enabled = true

    var displayTitle: String {
        if !title.isEmpty { return title }
        if kind == .meal, let meal { return meal.label }
        switch kind {
        case .protein: return String(localized: "Protéines du soir")
        case .water: return String(localized: "Un verre d'eau ?")
        case .weighIn: return String(localized: "Pesée du matin")
        case .training: return String(localized: "Séance du jour")
        default: return String(localized: "Rappel")
        }
    }

    var daysLabel: String {
        if days.isEmpty || days.count == 7 { return String(localized: "tous les jours") }
        if days == [2, 3, 4, 5, 6] { return String(localized: "en semaine") }
        if days == [1, 7] { return String(localized: "le week-end") }
        // Jours abrégés dans la langue de l'app (lun, mar… ou Mon, Tue…) ; 1 = dimanche, comme Calendar.
        let names = Calendar.current.shortStandaloneWeekdaySymbols
        return [2, 3, 4, 5, 6, 7, 1].filter(days.contains).map { names[$0 - 1].lowercased() }.joined(separator: " ")
    }

    var summary: String {
        var text = "\(time.label), \(daysLabel)"
        if let everyHours { text += ", toutes les \(everyHours) h jusqu'à \(until) h" }
        return text
    }

    func fires(on date: Date, calendar: Calendar = .current) -> Bool {
        days.isEmpty || days.contains(calendar.component(.weekday, from: date))
    }

    /// Les rappels proposés au départ : tout se modifie ou se supprime.
    static let defaults: [Reminder] = [
        Reminder(kind: .meal, meal: .petit_dejeuner, time: .init(hour: 7, minute: 30)),
        Reminder(kind: .meal, meal: .dejeuner, time: .init(hour: 13, minute: 0)),
        Reminder(kind: .meal, meal: .diner, time: .init(hour: 19, minute: 0)),
        Reminder(kind: .protein, time: .init(hour: 20, minute: 30)),
        Reminder(kind: .weighIn, time: .init(hour: 7, minute: 15)),
        Reminder(kind: .water, time: .init(hour: 10, minute: 0), everyHours: 2, until: 18, enabled: false),
        Reminder(kind: .training, time: .init(hour: 18, minute: 0), days: [2, 4, 6], enabled: false),
    ]
}

enum ReminderStore {
    private static let key = "reminders.v2"

    static func load() -> [Reminder] {
        guard let data = UserDefaults.standard.data(forKey: key), let list = try? JSONDecoder().decode([Reminder].self, from: data) else {
            return Reminder.defaults
        }
        return list
    }

    static func save(_ list: [Reminder]) {
        if let data = try? JSONEncoder().encode(list) { UserDefaults.standard.set(data, forKey: key) }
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
    /// iOS garde au plus 64 notifications en attente (le repos en prend une) : on planifie les prochains jours seulement.
    private static let maxPending = 60
    private static let horizon = 5

    static func registerCategories() {
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: "MEAL", actions: [
                UNNotificationAction(identifier: ReminderAction.logMeal, title: "Noter", options: [.foreground]),
            ], intentIdentifiers: []),
            UNNotificationCategory(identifier: "WATER", actions: [
                UNNotificationAction(identifier: ReminderAction.water250, title: String(localized: "+25 cl"), options: []),
                UNNotificationAction(identifier: ReminderAction.water500, title: String(localized: "+50 cl"), options: []),
            ], intentIdentifiers: []),
            UNNotificationCategory(identifier: "PROTEIN", actions: [
                UNNotificationAction(identifier: ReminderAction.protein20, title: String(localized: "+20 g de protéines"), options: []),
                UNNotificationAction(identifier: ReminderAction.logMeal, title: String(localized: "Noter un repas"), options: [.foreground]),
            ], intentIdentifiers: []),
            UNNotificationCategory(identifier: "WEIGH", actions: [
                UNNotificationAction(identifier: ReminderAction.weigh, title: String(localized: "Noter mon poids"), options: [.foreground]),
            ], intentIdentifiers: []),
            UNNotificationCategory(identifier: "TRAINING", actions: [
                UNNotificationAction(identifier: ReminderAction.startWorkout, title: String(localized: "Démarrer la séance"), options: [.foreground]),
            ], intentIdentifiers: []),
            UNNotificationCategory(identifier: "CUSTOM", actions: [], intentIdentifiers: []),
        ])
    }

    private struct Today {
        var day: NutritionDay
        var weighed: Bool
        var trained: Bool
        var next: String?
    }

    /// Replanifie tous les rappels d'après la liste et ce qui est déjà fait aujourd'hui.
    static func refresh() async {
        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)

        let reminders = ReminderStore.load().filter(\.enabled)
        guard !reminders.isEmpty else { return }
        let calendar = Calendar.current
        let now = Date.now
        let startOfToday = calendar.startOfDay(for: now)
        let todayKey = Day.key(now)
        let today = try? await AppDatabase.shared.writer.read { db -> Today in
            Today(
                day: try NutritionDay.load(todayKey, db),
                weighed: try Bool.fetchOne(db, sql: "SELECT COUNT(*) > 0 FROM bodyMetric WHERE weightKg IS NOT NULL AND date >= ?", arguments: [startOfToday]) ?? false,
                trained: try Bool.fetchOne(db, sql: "SELECT COUNT(*) > 0 FROM workout WHERE startedAt >= ?", arguments: [startOfToday]) ?? false,
                next: try Queries.nextRoutineId(db).flatMap { try Routine.fetchOne(db, key: $0)?.name }
            )
        }
        let needs = Nutrition.needs(profile: ProfileStore.load(), weightKg: today?.day.weight)

        var requests: [UNNotificationRequest] = []
        for offset in 0..<horizon {
            guard let dayDate = calendar.date(byAdding: .day, value: offset, to: startOfToday) else { continue }
            let isToday = offset == 0
            for reminder in reminders where reminder.fires(on: dayDate, calendar: calendar) {
                // Les heures du jour : une seule, ou toutes les N heures.
                var hours: [ReminderTime] = [reminder.time]
                if let every = reminder.everyHours, every > 0 {
                    hours = stride(from: reminder.time.hour, through: max(reminder.time.hour, reminder.until), by: every)
                        .map { ReminderTime(hour: $0, minute: reminder.time.minute) }
                }
                for time in hours {
                    guard let fire = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: dayDate), fire > now,
                          let content = content(for: reminder, isToday: isToday, today: today, needs: needs) else { continue }
                    content.userInfo["day"] = Day.key(dayDate)
                    let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
                    let id = "\(prefix)\(reminder.id.uuidString).\(Day.key(dayDate)).\(time.hour)\(time.minute)"
                    requests.append(UNNotificationRequest(identifier: id, content: content,
                                                          trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)))
                }
            }
        }
        // Les plus proches d'abord, dans la limite d'iOS.
        let sorted = requests.sorted {
            (($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? .distantFuture)
                < (($1.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? .distantFuture)
        }
        for request in sorted.prefix(maxPending) { try? await center.add(request) }
    }

    /// Le contenu d'un rappel, ou nil s'il doit se taire (déjà fait aujourd'hui).
    private static func content(for reminder: Reminder, isToday: Bool, today: Today?, needs: Needs) -> UNMutableNotificationContent? {
        let content = UNMutableNotificationContent()
        content.sound = .default
        // Urgente : passe à travers Ne pas déranger et les modes de concentration (pas le mode silence).
        content.interruptionLevel = .timeSensitive
        content.title = reminder.displayTitle
        var body = ""
        switch reminder.kind {
        case .meal:
            if isToday, let meal = reminder.meal, today?.day.entries.contains(where: { $0.meal == meal }) == true { return nil }
            content.categoryIdentifier = "MEAL"
            content.userInfo["meal"] = (reminder.meal ?? .dejeuner).rawValue
            body = switch reminder.meal ?? .dejeuner {
            case .petit_dejeuner: String(localized: "Note ton petit-déj. Des protéines dès le matin aident à atteindre tes \(Int(needs.protein)) g.")
            case .collation: String(localized: "Une collation ? Note-la, même petite : c'est souvent là que les calories se cachent.")
            case .diner: String(localized: "Note ton dîner pour boucler la journée.")
            default: String(localized: "Qu'est-ce que tu manges ? Ça prend 20 secondes à noter.")
            }
        case .protein:
            content.categoryIdentifier = "PROTEIN"
            if isToday {
                let missing = needs.protein - (today?.day.totals.protein ?? 0)
                guard missing >= 20 else { return nil }
                if reminder.title.isEmpty { content.title = String(localized: "Il te manque \(Int(missing)) g de protéines") }
                body = String(localized: "Un skyr, un shaker ou des œufs avant la fin de la journée ? Objectif : \(Int(needs.protein)) g.")
            } else {
                body = String(localized: "Vérifie ton total : objectif \(Int(needs.protein)) g.")
            }
        case .water:
            content.categoryIdentifier = "WATER"
            let goal = needs.waterL ?? 2
            if isToday {
                let drunk = Double(today?.day.waterMl ?? 0) / 1000
                guard drunk < goal else { return nil }
                body = String(localized: "Tu en es à \(Format.number(drunk)) L sur \(Format.number(goal)) L.")
            } else {
                body = String(localized: "Objectif : \(Format.number(goal)) L aujourd'hui.")
            }
        case .weighIn:
            if isToday, today?.weighed == true { return nil }
            content.categoryIdentifier = "WEIGH"
            body = String(localized: "À jeun, après les toilettes : c'est la mesure la plus fiable pour suivre ta tendance.")
        case .training:
            if isToday, today?.trained == true { return nil }
            content.categoryIdentifier = "TRAINING"
            if reminder.title.isEmpty, let next = today?.next { content.title = String(localized: "Séance du jour : \(next)") }
            body = String(localized: "Ton programme t'attend, et le repos se compte tout seul.")
        case .custom:
            content.categoryIdentifier = "CUSTOM"
        }
        content.body = reminder.message.isEmpty ? body : reminder.message
        content.threadIdentifier = content.categoryIdentifier
        return content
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
