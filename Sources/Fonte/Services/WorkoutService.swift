// La séance en cours : la démarrer, noter les séries, la terminer. Équivalent de src/session.ts.
import Foundation
import SwiftData
import SwiftUI
import FonteKit

@MainActor
struct WorkoutService {
    let context: ModelContext

    // MARK: Lecture

    func activeWorkout() -> Workout? {
        var descriptor = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt == nil }, sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    func finishedWorkouts() -> [Workout] {
        let descriptor = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil }, sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        return (try? context.fetch(descriptor)) ?? []
    }

    func routines() -> [Routine] {
        let descriptor = FetchDescriptor<Routine>(predicate: #Predicate { !$0.isArchived }, sortBy: [SortDescriptor(\.sort)])
        return (try? context.fetch(descriptor)) ?? []
    }

    /// La séance type qui suit la dernière faite, dans l'ordre de rotation.
    func nextRoutine() -> Routine? {
        let all = routines()
        guard !all.isEmpty else { return nil }
        let last = finishedWorkouts().first { $0.routine != nil }?.routine
        guard let last, let index = all.firstIndex(where: { $0.persistentModelID == last.persistentModelID }) else { return all.first }
        return all[(index + 1) % all.count]
    }

    /// Les séries faites la dernière fois sur cet exercice (hors séance en cours).
    func previousSets(of exercise: Exercise, excluding workout: Workout? = nil) -> (date: Date, sets: [WorkoutSet])? {
        for past in finishedWorkouts() where past.persistentModelID != workout?.persistentModelID {
            if let entry = past.orderedEntries.first(where: { $0.exercise?.persistentModelID == exercise.persistentModelID }), !entry.doneSets.isEmpty {
                return (past.startedAt, entry.doneSets)
            }
        }
        return nil
    }

    /// Toutes les séries de travail faites sur un exercice, de la plus ancienne à la plus récente.
    func history(of exercise: Exercise) -> [DatedSet] {
        finishedWorkouts().reversed().flatMap { workout in
            workout.orderedEntries.filter { $0.exercise?.persistentModelID == exercise.persistentModelID }.flatMap { entry in
                entry.doneSets.map { DatedSet(date: $0.doneAt ?? workout.startedAt, weight: $0.weight, reps: $0.reps, type: $0.type) }
            }
        }
    }

    func records(of exercise: Exercise) -> PersonalRecords {
        PersonalRecords(sets: history(of: exercise))
    }

    func suggestion(for entry: WorkoutEntry) -> Suggestion? {
        guard let exercise = entry.exercise, let previous = previousSets(of: exercise, excluding: entry.workout) else { return nil }
        return Progression.suggest(kind: exercise.kind, increment: exercise.incrementKg, repMin: entry.repMin, repMax: entry.repMax,
                                   previous: previous.sets.map(\.record))
    }

    // MARK: Écriture

    @discardableResult
    func start(routine: Routine?) -> Workout {
        if let active = activeWorkout() { return active }
        let workout = Workout(name: routine?.name ?? "Séance libre", routine: routine)
        context.insert(workout)
        for item in routine?.orderedItems ?? [] {
            guard let exercise = item.exercise, !exercise.isArchived else { continue }
            add(exercise, to: workout, sets: item.sets, repMin: item.repMin, repMax: item.repMax, rest: item.restSeconds, superset: item.superset)
        }
        save()
        return workout
    }

    /// Ajoute un exercice en fin de séance, ses séries préremplies avec la charge proposée.
    @discardableResult
    func add(_ exercise: Exercise, to workout: Workout, sets: Int = 3, repMin: Int? = nil, repMax: Int? = nil, rest: Int? = nil, superset: String? = nil) -> WorkoutEntry {
        let entry = WorkoutEntry(exercise: exercise, order: (workout.entries.map(\.order).max() ?? -1) + 1, targetSets: sets,
                                 repMin: repMin ?? exercise.repMin, repMax: repMax ?? exercise.repMax,
                                 restSeconds: rest ?? exercise.restSeconds, superset: superset)
        entry.workout = workout
        context.insert(entry)
        let hint = suggestion(for: entry)
        let previous = previousSets(of: exercise, excluding: workout)?.sets.filter { $0.type.isWorking } ?? []
        for index in 0..<max(1, sets) {
            let weight = hint?.weight ?? previous[safe: index]?.weight ?? previous.last?.weight
            let reps = hint?.reps ?? previous[safe: index]?.reps
            let set = WorkoutSet(index: index, weight: weight, reps: reps)
            set.entry = entry
            context.insert(set)
        }
        save()
        return entry
    }

    @discardableResult
    func addSet(to entry: WorkoutEntry, type: SetType = .normal) -> WorkoutSet {
        let last = entry.orderedSets.last
        let set = WorkoutSet(index: (last?.index ?? -1) + 1, weight: last?.weight, reps: last?.reps, type: type)
        set.entry = entry
        context.insert(set)
        save()
        return set
    }

    /// Les échauffements calculés (barre, 40, 60, 80 %), placés avant les séries de travail.
    func addWarmups(to entry: WorkoutEntry) {
        guard let target = entry.orderedSets.first(where: { $0.type.isWorking })?.weight else { return }
        let warmups = Training.warmup(target: target)
        guard !warmups.isEmpty else { return }
        for set in entry.sets { set.index += warmups.count }
        for (index, warmup) in warmups.enumerated() {
            let set = WorkoutSet(index: index, weight: warmup.weight, reps: warmup.reps, type: .warmup)
            set.entry = entry
            context.insert(set)
        }
        save()
    }

    func toggle(_ set: WorkoutSet) {
        set.isDone.toggle()
        set.doneAt = set.isDone ? .now : nil
        save()
    }

    func delete(_ set: WorkoutSet) {
        context.delete(set)
        save()
    }

    /// Remplace l'exercice (machine prise…). Si des séries sont faites, l'ancien reste et le nouveau s'ajoute à la suite.
    func replace(_ entry: WorkoutEntry, with exercise: Exercise) {
        guard let workout = entry.workout else { return }
        if entry.doneSets.isEmpty {
            let order = entry.order, sets = entry.targetSets
            context.delete(entry)
            let replacement = add(exercise, to: workout, sets: sets)
            replacement.order = order
        } else {
            for other in workout.entries where other.order > entry.order { other.order += 1 }
            let replacement = add(exercise, to: workout, sets: entry.targetSets)
            replacement.order = entry.order + 1
        }
        save()
    }

    func remove(_ entry: WorkoutEntry) {
        context.delete(entry)
        save()
    }

    func move(_ workout: Workout, from source: IndexSet, to destination: Int) {
        var entries = workout.orderedEntries
        entries.move(fromOffsets: source, toOffset: destination)
        for (order, entry) in entries.enumerated() { entry.order = order }
        save()
    }

    /// Termine la séance : les séries non cochées sont retirées. Une séance vide est supprimée.
    func finish(_ workout: Workout, notes: String?) {
        for entry in workout.entries {
            for set in entry.sets where !set.isDone { context.delete(set) }
            if entry.sets.allSatisfy({ !$0.isDone }) { context.delete(entry) }
        }
        if workout.doneSets.isEmpty {
            context.delete(workout)
        } else {
            workout.endedAt = .now
            workout.notes = notes?.isEmpty == true ? nil : notes
        }
        save()
    }

    func cancel(_ workout: Workout) {
        context.delete(workout)
        save()
    }

    /// Les records battus pendant une séance, par exercice (écran de fin de séance).
    func recordsBeaten(in workout: Workout) -> [(exercise: String, kinds: [RecordKind])] {
        workout.orderedEntries.compactMap { entry -> (exercise: String, kinds: [RecordKind])? in
            guard let exercise = entry.exercise, exercise.kind.hasOneRepMax else { return nil }
            var records = PersonalRecords(sets: history(of: exercise).filter { $0.date < workout.startedAt })
            var beaten = Set<RecordKind>()
            for set in entry.doneSets { beaten.formUnion(records.absorb(DatedSet(date: .now, weight: set.weight, reps: set.reps, type: set.type))) }
            return beaten.isEmpty ? nil : (exercise.name, RecordKind.allCases.filter(beaten.contains))
        }
    }

    func save() { try? context.save() }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
