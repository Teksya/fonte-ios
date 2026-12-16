// Les séances faites, recopiées dans le Calendrier d'iOS (EventKit), dans un calendrier « Fonte » à part.
// Chaque événement porte le lien fonte://seance/<uuid> : on le retrouve pour le mettre à jour ou l'enlever
// quand la séance change ou disparaît de l'historique. Les séances prévues restent dans l'agenda abonné du site.
import Foundation
import EventKit
import GRDB
import FonteKit

@MainActor
enum CalendarService {
    static let enabledKey = "calendarExport"
    private static let calendarKey = "calendarExportId"
    private static let store = EKEventStore()
    private static var observation: AnyDatabaseCancellable?
    private static var debounce: Task<Void, Never>?

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    /// Demande l'accès, puis recopie tout l'historique. Renvoie false si l'accès est refusé.
    static func enable() async -> Bool {
        guard (try? await store.requestFullAccessToEvents()) == true else { return false }
        UserDefaults.standard.set(true, forKey: enabledKey)
        start()
        return true
    }

    /// Arrête la copie. Le calendrier « Fonte » est retiré, avec ses événements.
    static func disable() {
        UserDefaults.standard.set(false, forKey: enabledKey)
        observation = nil
        if let calendar = existingCalendar() { try? store.removeCalendar(calendar, commit: true) }
        UserDefaults.standard.removeObject(forKey: calendarKey)
    }

    /// Au lancement, et après `enable()` : suit les changements des séances.
    static func start() {
        guard isEnabled, observation == nil, EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return }
        observation = DatabaseRegionObservation(tracking: Table("workout"))
            .start(in: AppDatabase.shared.writer, onError: { _ in }) { _ in
                Task { @MainActor in schedule() }
            }
        Task { try? sync() }
    }

    private static func schedule() {
        debounce?.cancel()
        debounce = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { try? sync() }
        }
    }

    /// Met le calendrier d'accord avec l'historique : ajoute, met à jour, enlève.
    static func sync() throws {
        guard let calendar = try calendar() else { return }
        let details = try AppDatabase.shared.writer.read { db in
            try Workout.filter(sql: "endedAt IS NOT NULL").order(sql: "startedAt").fetchAll(db)
                .map { try Queries.detail(of: $0, db, withHints: false) }
        }
        // EventKit ne cherche pas sur plus de 4 ans d'un coup.
        let end = Date.now.addingTimeInterval(86_400)
        let start = max(details.first?.workout.startedAt ?? end, end.addingTimeInterval(-4 * 365 * 86_400))
        let predicate = store.predicateForEvents(withStart: start.addingTimeInterval(-86_400), end: end, calendars: [calendar])
        var existing = Dictionary(store.events(matching: predicate).compactMap { e in e.url.map { ($0, e) } }, uniquingKeysWith: { a, _ in a })

        for detail in details where detail.workout.startedAt >= start {
            let url = URL(string: "fonte://seance/\(detail.workout.uuid.uuidString)")!
            let event = existing.removeValue(forKey: url) ?? EKEvent(eventStore: store)
            let notes = "\(detail.workingSetCount) séries de travail · \(Format.number(detail.volume, maxDecimals: 0)) kg"
                + (detail.workout.notes.map { "\n\($0)" } ?? "")
            let endedAt = detail.workout.endedAt ?? detail.workout.startedAt
            guard event.title != detail.workout.name || event.startDate != detail.workout.startedAt
                    || event.endDate != endedAt || event.notes != notes
                    || event.calendar?.calendarIdentifier != calendar.calendarIdentifier else { continue }
            event.calendar = calendar
            event.title = detail.workout.name
            event.startDate = detail.workout.startedAt
            event.endDate = endedAt
            event.notes = notes
            event.url = url
            try store.save(event, span: .thisEvent, commit: false)
        }
        // Ce qui reste n'est plus dans l'historique (séance supprimée).
        for event in existing.values { try store.remove(event, span: .thisEvent, commit: false) }
        try store.commit()
    }

    private static func existingCalendar() -> EKCalendar? {
        UserDefaults.standard.string(forKey: calendarKey).flatMap { store.calendar(withIdentifier: $0) }
    }

    /// Le calendrier « Fonte », créé au premier export (iCloud s'il est actif, sinon sur l'iPhone).
    private static func calendar() throws -> EKCalendar? {
        if let calendar = existingCalendar() { return calendar }
        guard let source = store.defaultCalendarForNewEvents?.source
                ?? store.sources.first(where: { $0.sourceType == .local }) else { return nil }
        let calendar = EKCalendar(for: .event, eventStore: store)
        calendar.title = "Fonte"
        calendar.cgColor = CGColor(red: 37 / 255, green: 99 / 255, blue: 235 / 255, alpha: 1)
        calendar.source = source
        try store.saveCalendar(calendar, commit: true)
        UserDefaults.standard.set(calendar.calendarIdentifier, forKey: calendarKey)
        return calendar
    }
}
