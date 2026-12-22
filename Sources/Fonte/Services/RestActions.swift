// Ce que font les boutons du repos hors de l'écran de séance : Live Activity (Sources/Shared/RestIntents.swift)
// et Apple Watch (WatchBridge.swift).
import Foundation
import FonteKit

@MainActor
enum RestActions {
    #if APP_INTENTS
    static func register() {
        RestIntentHandler.handle = { action in perform(action) }
        ControlIntentHandler.startWorkout = { AppActions.startNextWorkout() }
        ControlIntentHandler.addWater = { ml in
            try NutritionService().addWater(ml, day: Day.key())
            await WidgetService.refresh()
        }
    }
    #endif

    static func perform(_ action: RestAction) {
        let timer = RestTimer.shared
        timer.restoreFromActivity()
        switch action {
        case .addTime: timer.adjust(by: 15)
        case .skip: timer.skip()
        case .setDone: completeCurrentSet()
        }
    }

    /// La série à faire maintenant : celle annoncée par le repos, sinon la première pas encore cochée.
    static func currentSet(in detail: WorkoutDetail) -> (entry: EntryDetail, set: WorkoutSet)? {
        if let id = RestTimer.shared.nextSetId,
           let entry = detail.entries.first(where: { $0.sets.contains { $0.id == id } }),
           let set = entry.sets.first(where: { $0.id == id }), !set.isDone {
            return (entry, set)
        }
        for entry in detail.entries {
            if let set = entry.sets.first(where: { !$0.isDone }) { return (entry, set) }
        }
        return nil
    }

    /// Coche la série à faire, puis lance le repos suivant, comme si on l'avait cochée dans l'app.
    private static func completeCurrentSet() {
        let timer = RestTimer.shared
        let database = AppDatabase.shared
        guard let detail = try? database.writer.read({ db in try Queries.activeDetail(db) }),
              let current = currentSet(in: detail),
              (try? WorkoutService().toggle(current.set)) != nil,
              let updated = try? database.writer.read({ db in try Queries.activeDetail(db) }),
              let entry = updated.entries.first(where: { $0.sets.contains { $0.id == current.set.id } }),
              let done = entry.sets.first(where: { $0.id == current.set.id }) else { return }
        if let plan = updated.restPlan(after: done, in: entry) {
            timer.start(plan, workout: updated.workout)
        } else {
            timer.skip()
        }
    }
}

/// Les actions qu'on lance depuis une notification, un lien `fonte://`, Siri ou la montre.
@MainActor
enum AppActions {
    static func startNextWorkout() {
        let next = try? AppDatabase.shared.writer.read { db in try Queries.nextRoutineId(db) }
        attempt { try WorkoutService().start(routineId: next ?? nil) }
        AppRouter.shared.tab = .session
    }

    /// `fonte://seance/demarrer`, `fonte://seance`, `fonte://nutrition`, `fonte://eau/250`, `fonte://corps`,
    /// `fonte://partage?s=…` (séance type reçue, voir ShareRoutineView.swift).
    static func open(_ url: URL) {
        guard url.scheme == "fonte" else { return }
        let parts = [url.host() ?? ""] + url.pathComponents.filter { $0 != "/" }
        switch parts.first {
        case "seance":
            if parts.dropFirst().first == "demarrer" { startNextWorkout() } else { AppRouter.shared.tab = .session }
        case "nutrition":
            AppRouter.shared.tab = .nutrition
        case "eau":
            if let ml = parts.dropFirst().first.flatMap(Int.init) { attempt { try NutritionService().addWater(ml, day: Day.key()) } }
            AppRouter.shared.tab = .nutrition
        case "partage":
            if let shared = SharedRoutine(link: url) {
                AppRouter.shared.sharedRoutine = shared
            } else {
                FailureAlert.show(String(localized: "Ce lien de séance type est incomplet ou abîmé. Demande à la personne de le renvoyer."),
                                  title: String(localized: "Lien illisible"))
            }
        case "corps":
            AppRouter.shared.tab = .body
        default:
            break
        }
    }
}
