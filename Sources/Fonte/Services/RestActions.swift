// Ce que font les boutons de la Live Activity, dans l'app (voir Sources/Shared/RestIntents.swift).
#if APP_INTENTS
import Foundation
import FonteKit

@MainActor
enum RestActions {
    static func register() {
        RestIntentHandler.handle = { action in perform(action) }
    }

    static func perform(_ action: RestAction) {
        let timer = RestTimer.shared
        timer.restoreFromActivity()
        switch action {
        case .addTime: timer.adjust(by: 15)
        case .skip: timer.skip()
        case .setDone: completeNextSet()
        }
    }

    /// Coche la série annoncée, puis lance le repos suivant, comme si on l'avait cochée dans l'app.
    private static func completeNextSet() {
        let timer = RestTimer.shared
        let database = AppDatabase.shared
        guard let setId = timer.nextSetId,
              let detail = try? database.writer.read({ db in try Queries.activeDetail(db) }),
              let set = detail.entries.flatMap(\.sets).first(where: { $0.id == setId }), !set.isDone,
              (try? WorkoutService().toggle(set)) != nil,
              let updated = try? database.writer.read({ db in try Queries.activeDetail(db) }),
              let entry = updated.entries.first(where: { $0.sets.contains { $0.id == setId } }),
              let done = entry.sets.first(where: { $0.id == setId }) else { return }
        if let plan = updated.restPlan(after: done, in: entry) {
            timer.start(plan, workout: updated.workout)
        } else {
            timer.skip()
        }
    }
}
#endif
