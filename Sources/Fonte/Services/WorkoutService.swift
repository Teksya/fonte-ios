// La séance en cours : la démarrer, noter les séries, la terminer. Équivalent de src/session.ts.
// Toutes les écritures passent par ici ; les écrans se mettent à jour tout seuls (LiveQuery).
import Foundation
import GRDB
import FonteKit

struct WorkoutService {
    var database: AppDatabase = .shared
    private var writer: any DatabaseWriter { database.writer }

    // MARK: Séance

    @discardableResult
    func start(routineId: Int64?) throws -> Int64 {
        try writer.write { db in
            if let active = try Queries.activeWorkout(db) { return active.id! }
            let routine = try routineId.flatMap { try Routine.fetchOne(db, key: $0) }
            var workout = Workout(name: routine?.name ?? "Séance libre", routineId: routine?.id, isDeload: DeloadPlan.isDeloadWeek())
            try workout.insert(db)
            if let routineId = routine?.id {
                let items = try RoutineItem.filter(sql: "routineId = ?", arguments: [routineId]).order(sql: "sort").fetchAll(db)
                for item in items {
                    guard let exercise = try Exercise.fetchOne(db, key: item.exerciseId), !exercise.isArchived else { continue }
                    try Self.add(exercise, to: workout, sets: workout.isDeload ? Deload.sets(item.sets) : item.sets, repMin: item.repMin, repMax: item.repMax, rest: item.restSeconds, superset: item.superset, db)
                }
            }
            return workout.id!
        }
    }

    func add(exerciseId: Int64, to workoutId: Int64) throws {
        try writer.write { db in
            guard let exercise = try Exercise.fetchOne(db, key: exerciseId), let workout = try Workout.fetchOne(db, key: workoutId) else { return }
            try Self.add(exercise, to: workout, sets: 3, db)
        }
    }

    /// Ajoute un exercice en fin de séance, ses séries préremplies avec la charge proposée.
    @discardableResult
    private static func add(_ exercise: Exercise, to workout: Workout, sets: Int, repMin: Int? = nil, repMax: Int? = nil, rest: Int? = nil,
                            superset: String? = nil, position: Int? = nil, _ db: Database) throws -> WorkoutEntry {
        let last = try Int.fetchOne(db, sql: "SELECT MAX(position) FROM workoutEntry WHERE workoutId = ?", arguments: [workout.id]) ?? -1
        var entry = WorkoutEntry(workoutId: workout.id!, exerciseId: exercise.id!, position: position ?? last + 1, targetSets: sets,
                                 repMin: repMin ?? exercise.repMin, repMax: repMax ?? exercise.repMax,
                                 restSeconds: rest ?? exercise.restSeconds, superset: superset)
        try entry.insert(db)
        let previous = try Queries.previousSets(exerciseId: exercise.id!, before: workout, db).filter { $0.type.isWorking }
        var hint = Progression.suggest(kind: exercise.kind, increment: exercise.incrementKg, repMin: entry.repMin, repMax: entry.repMax,
                                       previous: previous.map(\.record))
        if workout.isDeload { hint = Deload.lighten(hint, kind: exercise.kind) }
        for index in 0..<max(1, sets) {
            var set = WorkoutSet(entryId: entry.id!, position: index,
                                 weight: hint?.weight ?? previous[safe: index]?.weight ?? previous.last?.weight,
                                 reps: hint?.reps ?? previous[safe: index]?.reps)
            try set.insert(db)
        }
        return entry
    }

    func addSet(to entryId: Int64, type: SetType = .normal) throws {
        try writer.write { db in
            let last = try WorkoutSet.filter(sql: "entryId = ?", arguments: [entryId]).order(sql: "position DESC").fetchOne(db)
            var set = WorkoutSet(entryId: entryId, position: (last?.position ?? -1) + 1, weight: last?.weight, reps: last?.reps, type: type)
            try set.insert(db)
        }
    }

    /// Les échauffements calculés (barre, 40, 60, 80 %), placés avant les séries de travail.
    func addWarmups(to entryId: Int64) throws {
        try writer.write { db in
            let sets = try WorkoutSet.filter(sql: "entryId = ?", arguments: [entryId]).order(sql: "position").fetchAll(db)
            guard let target = sets.first(where: { $0.type.isWorking })?.weight else { return }
            let warmups = Training.warmup(target: target)
            guard !warmups.isEmpty else { return }
            try db.execute(sql: "UPDATE workoutSet SET position = position + ? WHERE entryId = ?", arguments: [warmups.count, entryId])
            for (index, warmup) in warmups.enumerated() {
                var set = WorkoutSet(entryId: entryId, position: index, weight: warmup.weight, reps: warmup.reps, type: .warmup)
                try set.insert(db)
            }
        }
    }

    /// Enregistre une série modifiée (charge, reps, RPE, type).
    func save(_ set: WorkoutSet) throws {
        try writer.write { db in try set.update(db) }
    }

    /// Coche ou décoche une série ; renvoie la série à jour.
    @discardableResult
    func toggle(_ set: WorkoutSet) throws -> WorkoutSet {
        var updated = set
        updated.isDone.toggle()
        updated.doneAt = updated.isDone ? .now : nil
        try writer.write { db in try updated.update(db) }
        return updated
    }

    func delete(_ set: WorkoutSet) throws {
        _ = try writer.write { db in try set.delete(db) }
    }

    func update(_ entry: WorkoutEntry) throws {
        try writer.write { db in try entry.update(db) }
    }

    /// Remplace l'exercice (machine prise…). Si des séries sont faites, l'ancien reste et le nouveau s'ajoute juste après.
    func replace(_ entry: EntryDetail, with exerciseId: Int64) throws {
        try writer.write { db in
            guard let exercise = try Exercise.fetchOne(db, key: exerciseId), let workout = try Workout.fetchOne(db, key: entry.entry.workoutId) else { return }
            if entry.doneSets.isEmpty {
                _ = try entry.entry.delete(db)
                try Self.add(exercise, to: workout, sets: entry.entry.targetSets, position: entry.entry.position, db)
            } else {
                try db.execute(sql: "UPDATE workoutEntry SET position = position + 1 WHERE workoutId = ? AND position > ?",
                               arguments: [workout.id, entry.entry.position])
                try Self.add(exercise, to: workout, sets: entry.entry.targetSets, position: entry.entry.position + 1, db)
            }
        }
    }

    func remove(_ entry: WorkoutEntry) throws {
        _ = try writer.write { db in try entry.delete(db) }
    }

    func reorder(_ entries: [WorkoutEntry]) throws {
        try writer.write { db in
            for (position, entry) in entries.enumerated() {
                try db.execute(sql: "UPDATE workoutEntry SET position = ? WHERE id = ?", arguments: [position, entry.id])
            }
        }
    }

    /// Termine la séance : les séries non cochées sont retirées. Une séance vide est supprimée. Renvoie la séance gardée.
    @discardableResult
    func finish(_ workoutId: Int64, notes: String?) throws -> Workout? {
        try writer.write { db in
            try db.execute(sql: """
                DELETE FROM workoutSet WHERE NOT isDone AND entryId IN (SELECT id FROM workoutEntry WHERE workoutId = ?)
                """, arguments: [workoutId])
            try db.execute(sql: """
                DELETE FROM workoutEntry WHERE workoutId = ? AND NOT EXISTS (SELECT 1 FROM workoutSet WHERE entryId = workoutEntry.id)
                """, arguments: [workoutId])
            guard var workout = try Workout.fetchOne(db, key: workoutId) else { return nil }
            if try WorkoutEntry.filter(sql: "workoutId = ?", arguments: [workoutId]).fetchCount(db) == 0 {
                _ = try workout.delete(db)
                return nil
            }
            workout.endedAt = .now
            workout.notes = notes?.isEmpty == true ? nil : notes
            try workout.update(db)
            return workout
        }
    }

    func cancel(_ workoutId: Int64) throws {
        _ = try writer.write { db in try Workout.deleteOne(db, key: workoutId) }
    }

    func delete(workoutId: Int64) throws { try cancel(workoutId) }

    /// Les relevés d'Apple Santé : par série, et pour toute la séance.
    func saveHealth(workoutId: Int64, perSet: [Int64: Double], average: Double?, max: Double?, kcal: Double?) throws {
        try writer.write { db in
            for (setId, bpm) in perSet {
                try db.execute(sql: "UPDATE workoutSet SET heartRate = ? WHERE id = ?", arguments: [bpm, setId])
            }
            try db.execute(sql: "UPDATE workout SET avgHeartRate = ?, maxHeartRate = ?, activeKcal = ? WHERE id = ?",
                           arguments: [average, max, kcal, workoutId])
        }
    }

    // MARK: Fin de séance

    /// Les records battus pendant une séance, par exercice, en libellés (« 1RM estimé », « Record à 8 reps »).
    func recordsBeaten(in detail: WorkoutDetail) throws -> [(exercise: String, labels: [String])] {
        try database.writer.read { db in
            try detail.entries.compactMap { entry -> (exercise: String, labels: [String])? in
                guard entry.kind.hasOneRepMax else { return nil }
                let before = try Queries.history(exerciseId: entry.exercise.id!, db).filter { $0.date < detail.workout.startedAt }
                var records = PersonalRecords(sets: before)
                var beaten = Set<RecordKind>()
                var repCounts = Set<Int>()
                for set in entry.doneSets {
                    let kinds = records.absorb(DatedSet(date: .now, weight: set.weight, reps: set.reps, type: set.type))
                    beaten.formUnion(kinds)
                    if kinds.contains(.reps), let reps = set.reps { repCounts.insert(reps) }
                }
                guard !beaten.isEmpty else { return nil }
                let labels = RecordKind.allCases.filter { beaten.contains($0) && $0 != .reps }.map(\.label)
                    + repCounts.sorted().map { "Record à \($0) rep\($0 > 1 ? "s" : "")" }
                return (entry.exercise.name, labels)
            }
        }
    }

    // MARK: Séances types et exercices

    func install(_ program: Program) throws { try database.install(program) }

    @discardableResult
    func save(_ routine: Routine) throws -> Routine {
        var routine = routine
        try writer.write { db in try routine.save(db) }
        return routine
    }

    func save(_ item: RoutineItem) throws {
        var item = item
        try writer.write { db in try item.save(db) }
    }

    func delete(_ item: RoutineItem) throws {
        _ = try writer.write { db in try item.delete(db) }
    }

    func reorder(_ items: [RoutineItem]) throws {
        try writer.write { db in
            for (sort, item) in items.enumerated() {
                try db.execute(sql: "UPDATE routineItem SET sort = ? WHERE id = ?", arguments: [sort, item.id])
            }
        }
    }

    func addItem(exerciseId: Int64, to routineId: Int64) throws {
        try writer.write { db in
            let sort = (try Int.fetchOne(db, sql: "SELECT MAX(sort) FROM routineItem WHERE routineId = ?", arguments: [routineId]) ?? -1) + 1
            var item = RoutineItem(routineId: routineId, exerciseId: exerciseId, sort: sort, sets: 3)
            try item.insert(db)
        }
    }

    func save(_ exercise: Exercise) throws {
        var exercise = exercise
        try writer.write { db in try exercise.save(db) }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
