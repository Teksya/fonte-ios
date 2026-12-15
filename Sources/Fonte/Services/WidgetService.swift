// Le résumé du jour pour les widgets (écran d'accueil, écran verrouillé) : écrit dans le groupe d'apps
// à chaque changement du journal, de l'eau ou des séances.
import Foundation
import GRDB
import WidgetKit
import FonteKit

@MainActor
enum WidgetService {
    private static var observation: AnyDatabaseCancellable?
    private static var debounce: Task<Void, Never>?

    static func start() {
        guard observation == nil else { return }
        observation = DatabaseRegionObservation(tracking: Table("foodEntry"), Table("waterEntry"), Table("workout"), Table("routine"))
            .start(in: AppDatabase.shared.writer, onError: { _ in }) { _ in
                Task { @MainActor in schedule() }
            }
        Task { await refresh() }
    }

    private static func schedule() {
        debounce?.cancel()
        debounce = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { await refresh() }
        }
    }

    static func refresh() async {
        let today = Day.key()
        let weekStart = Calendar.current.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        guard let data = try? await AppDatabase.shared.writer.read({ db in
            (
                day: try NutritionDay.load(today, db),
                next: try Queries.nextRoutineId(db).flatMap { try Routine.fetchOne(db, key: $0)?.name },
                active: try Queries.activeWorkout(db)?.name,
                week: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout WHERE endedAt IS NOT NULL AND startedAt >= ?", arguments: [weekStart]) ?? 0
            )
        }) else { return }
        let needs = Nutrition.needs(profile: ProfileStore.load(), weightKg: data.day.weight)
        let totals = data.day.totals
        let snapshot = WidgetSnapshot(day: today, nextRoutine: data.next, workoutInProgress: data.active, workoutsThisWeek: data.week,
                                      kcal: totals.kcal, kcalTarget: needs.kcal, protein: totals.protein, proteinTarget: needs.protein,
                                      waterMl: data.day.waterMl, waterTargetMl: needs.waterL.map { Int($0 * 1000) })
        guard snapshot != WidgetSnapshot.load() else { return }
        snapshot.save()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
