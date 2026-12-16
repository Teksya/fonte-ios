// Les lectures de l'app, regroupées en « vues » toutes prêtes pour les écrans.
import Foundation
import GRDB
import FonteKit

/// Un exercice de séance avec tout ce que l'écran montre.
struct EntryDetail: Identifiable, Hashable {
    var entry: WorkoutEntry
    var exercise: Exercise
    var sets: [WorkoutSet]
    /// Séries de travail de la dernière fois (colonne « Précédent »).
    var previous: [WorkoutSet]
    var suggestion: Suggestion?
    var id: Int64? { entry.id }

    var kind: ExerciseKind { exercise.kind }
    var doneSets: [WorkoutSet] { sets.filter(\.isDone) }
    var workingSets: [WorkoutSet] { sets.filter { $0.type.isWorking } }
}

struct WorkoutDetail: Identifiable, Hashable {
    var workout: Workout
    var entries: [EntryDetail]
    var id: Int64? { workout.id }

    var doneSets: [(EntryDetail, WorkoutSet)] { entries.flatMap { e in e.doneSets.map { (e, $0) } } }
    var workingSetCount: Int { doneSets.filter { $0.1.type.isWorking }.count }
    var volume: Double { doneSets.filter { $0.1.type.isWorking }.reduce(0) { $0 + Training.volume(kind: $1.0.kind, weight: $1.1.weight, reps: $1.1.reps) } }
}

struct RoutineDetail: Identifiable, Hashable {
    var routine: Routine
    var items: [(item: RoutineItem, exercise: Exercise)]
    var lastDone: Date?
    var id: Int64? { routine.id }

    static func == (a: RoutineDetail, b: RoutineDetail) -> Bool { a.routine == b.routine && a.items.map(\.item) == b.items.map(\.item) && a.lastDone == b.lastDone }
    func hash(into hasher: inout Hasher) { hasher.combine(routine) }
}

enum Queries {
    // MARK: Séances

    static func activeWorkout(_ db: Database) throws -> Workout? {
        try Workout.filter(sql: "endedAt IS NULL").order(sql: "startedAt DESC").fetchOne(db)
    }

    static func finishedWorkouts(_ db: Database, limit: Int? = nil) throws -> [Workout] {
        var request = Workout.filter(sql: "endedAt IS NOT NULL").order(sql: "startedAt DESC")
        if let limit { request = request.limit(limit) }
        return try request.fetchAll(db)
    }

    static func detail(of workout: Workout, _ db: Database, withHints: Bool) throws -> WorkoutDetail {
        let entries = try WorkoutEntry.filter(sql: "workoutId = ?", arguments: [workout.id]).order(sql: "position").fetchAll(db)
        var details: [EntryDetail] = []
        for entry in entries {
            guard let exercise = try Exercise.fetchOne(db, key: entry.exerciseId) else { continue }
            let sets = try WorkoutSet.filter(sql: "entryId = ?", arguments: [entry.id]).order(sql: "position").fetchAll(db)
            var previous: [WorkoutSet] = []
            var suggestion: Suggestion?
            if withHints {
                previous = try previousSets(exerciseId: exercise.id!, before: workout, db)
                suggestion = Progression.suggest(kind: exercise.kind, increment: exercise.incrementKg, repMin: entry.repMin, repMax: entry.repMax,
                                                 previous: previous.map(\.record))
                if workout.isDeload { suggestion = Deload.lighten(suggestion, kind: exercise.kind) }
            }
            details.append(EntryDetail(entry: entry, exercise: exercise, sets: sets, previous: previous.filter { $0.type.isWorking }, suggestion: suggestion))
        }
        return WorkoutDetail(workout: workout, entries: details)
    }

    static func activeDetail(_ db: Database) throws -> WorkoutDetail? {
        guard let workout = try activeWorkout(db) else { return nil }
        return try detail(of: workout, db, withHints: true)
    }

    /// Les séries faites la dernière fois sur cet exercice, dans une séance terminée avant celle-ci
    /// (hors décharge : la progression repart des charges d'avant).
    static func previousSets(exerciseId: Int64, before workout: Workout?, _ db: Database) throws -> [WorkoutSet] {
        let sql = """
            SELECT workoutEntry.id FROM workoutEntry JOIN workout ON workout.id = workoutEntry.workoutId
            WHERE workoutEntry.exerciseId = ? AND workout.endedAt IS NOT NULL AND workout.id IS NOT ? AND NOT workout.isDeload
              AND EXISTS (SELECT 1 FROM workoutSet WHERE workoutSet.entryId = workoutEntry.id AND workoutSet.isDone)
            ORDER BY workout.startedAt DESC LIMIT 1
            """
        guard let entryId = try Int64.fetchOne(db, sql: sql, arguments: [exerciseId, workout?.id]) else { return [] }
        return try WorkoutSet.filter(sql: "entryId = ? AND isDone", arguments: [entryId]).order(sql: "position").fetchAll(db)
    }

    /// Toutes les séries faites d'un exercice, de la plus ancienne à la plus récente.
    static func history(exerciseId: Int64, _ db: Database) throws -> [DatedSet] {
        let rows = try Row.fetchAll(db, sql: """
            SELECT workoutSet.weight, workoutSet.reps, workoutSet.type, COALESCE(workoutSet.doneAt, workout.startedAt) AS date
            FROM workoutSet JOIN workoutEntry ON workoutEntry.id = workoutSet.entryId JOIN workout ON workout.id = workoutEntry.workoutId
            WHERE workoutEntry.exerciseId = ? AND workoutSet.isDone AND workout.endedAt IS NOT NULL
            ORDER BY date, workoutSet.position
            """, arguments: [exerciseId])
        return rows.map { row in
            DatedSet(date: row["date"], weight: row["weight"], reps: row["reps"], type: SetType(rawValue: row["type"] ?? "") ?? .normal)
        }
    }

    static func routines(_ db: Database) throws -> [RoutineDetail] {
        let routines = try Routine.filter(sql: "isArchived = 0").order(sql: "sort, id").fetchAll(db)
        return try routines.map { routine in
            let items = try RoutineItem.filter(sql: "routineId = ?", arguments: [routine.id]).order(sql: "sort").fetchAll(db)
            let pairs: [(item: RoutineItem, exercise: Exercise)] = try items.compactMap { item in
                try Exercise.fetchOne(db, key: item.exerciseId).map { (item: item, exercise: $0) }
            }
            let last = try Date.fetchOne(db, sql: "SELECT MAX(startedAt) FROM workout WHERE routineId = ? AND endedAt IS NOT NULL", arguments: [routine.id])
            return RoutineDetail(routine: routine, items: pairs, lastDone: last)
        }
    }

    /// La séance type qui suit la dernière faite, dans l'ordre de rotation.
    static func nextRoutineId(_ db: Database) throws -> Int64? {
        let ids = try Int64.fetchAll(db, sql: "SELECT id FROM routine WHERE isArchived = 0 ORDER BY sort, id")
        guard !ids.isEmpty else { return nil }
        let last = try Int64.fetchOne(db, sql: "SELECT routineId FROM workout WHERE routineId IS NOT NULL AND endedAt IS NOT NULL ORDER BY startedAt DESC LIMIT 1")
        guard let last, let index = ids.firstIndex(of: last) else { return ids.first }
        return ids[(index + 1) % ids.count]
    }

    /// Les exercices déjà faits, du plus récent au plus ancien.
    static func doneExercises(_ db: Database) throws -> [Exercise] {
        try Exercise.fetchAll(db, sql: """
            SELECT exercise.* FROM exercise JOIN workoutEntry ON workoutEntry.exerciseId = exercise.id
            JOIN workout ON workout.id = workoutEntry.workoutId WHERE workout.endedAt IS NOT NULL
            GROUP BY exercise.id ORDER BY MAX(workout.startedAt) DESC
            """)
    }

    // MARK: Corps

    static func latestWeight(_ db: Database) throws -> Double? {
        try Double.fetchOne(db, sql: "SELECT weightKg FROM bodyMetric WHERE weightKg IS NOT NULL ORDER BY date DESC LIMIT 1")
    }

    // MARK: Nutrition

    /// Recherche dans les aliments : tous les mots tapés doivent être dans le nom ; favoris et débuts de nom d'abord.
    static func searchFoods(_ term: String, _ db: Database, limit: Int = 50) throws -> [Food] {
        let words = Foods.words(term)
        guard !words.isEmpty else {
            return try Food.filter(sql: "isFavorite").order(sql: "name").fetchAll(db)
        }
        let conditions = words.map { _ in "search LIKE ?" }.joined(separator: " AND ")
        let arguments = StatementArguments(words.map { "%\($0)%" }) + [words[0] + "%"] + [limit]
        return try Food.fetchAll(db, sql: """
            SELECT * FROM food WHERE \(conditions)
            ORDER BY isFavorite DESC, (search LIKE ?) DESC, length(name) LIMIT ?
            """, arguments: arguments)
    }

    /// Les aliments notés récemment, pour les ajouter en un geste.
    static func recentFoods(_ db: Database, limit: Int = 15) throws -> [FoodEntry] {
        try FoodEntry.fetchAll(db, sql: """
            SELECT * FROM foodEntry WHERE id IN (SELECT MAX(id) FROM foodEntry GROUP BY label) ORDER BY createdAt DESC LIMIT ?
            """, arguments: [limit])
    }
}
