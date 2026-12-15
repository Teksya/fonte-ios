// Les données de l'app, stockées sur le téléphone (SwiftData).
// Même forme que les tables du serveur (exercises, routines, routine_exercises, workouts, workout_sets, body_metrics) :
// `uuid` servira de client_id à la synchro.
import Foundation
import SwiftData
import FonteKit

@Model
final class Exercise {
    @Attribute(.unique) var uuid: UUID = UUID()
    var name: String = ""
    var muscleRaw: String = Muscle.autre.rawValue
    var equipmentRaw: String = Equipment.autre.rawValue
    var kindRaw: String = ExerciseKind.weight.rawValue
    var levelRaw: String = Level.debutant.rawValue
    var restSeconds: Int = 120
    var repMin: Int = 8
    var repMax: Int = 12
    var incrementKg: Double = 2.5
    /// Note épinglée : réapparaît à chaque fois qu'on fait l'exercice.
    var notes: String?
    var howto: String?
    var imageKey: String?
    var isCustom: Bool = false
    var isArchived: Bool = false

    init(name: String, muscle: Muscle, equipment: Equipment, kind: ExerciseKind, restSeconds: Int, repMin: Int, repMax: Int,
         incrementKg: Double, level: Level = .debutant, howto: String? = nil, imageKey: String? = nil, isCustom: Bool = false) {
        self.name = name; self.muscleRaw = muscle.rawValue; self.equipmentRaw = equipment.rawValue; self.kindRaw = kind.rawValue
        self.levelRaw = level.rawValue; self.restSeconds = restSeconds; self.repMin = repMin; self.repMax = repMax
        self.incrementKg = incrementKg; self.howto = howto; self.imageKey = imageKey; self.isCustom = isCustom
    }

    convenience init(template t: ExerciseTemplate) {
        self.init(name: t.name, muscle: t.muscle, equipment: t.equipment, kind: t.kind, restSeconds: t.rest, repMin: t.repMin,
                  repMax: t.repMax, incrementKg: t.increment, level: t.level, howto: t.howto, imageKey: t.imageKey)
    }

    var muscle: Muscle { get { Muscle(rawValue: muscleRaw) ?? .autre } set { muscleRaw = newValue.rawValue } }
    var equipment: Equipment { get { Equipment(rawValue: equipmentRaw) ?? .autre } set { equipmentRaw = newValue.rawValue } }
    var kind: ExerciseKind { get { ExerciseKind(rawValue: kindRaw) ?? .weight } set { kindRaw = newValue.rawValue } }
    var level: Level { get { Level(rawValue: levelRaw) ?? .debutant } set { levelRaw = newValue.rawValue } }

    var imageURL: URL? {
        guard let imageKey, let key = imageKey.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: "https://raw.githubusercontent.com/yuhonas/free-exercise-db/main/exercises/\(key)/0.jpg")
    }
}

/// Une séance type (« Push », « Full body A »). Les séances types tournent dans l'ordre de `sort`.
@Model
final class Routine {
    @Attribute(.unique) var uuid: UUID = UUID()
    var name: String = ""
    var notes: String?
    var sort: Int = 0
    var isArchived: Bool = false
    @Relationship(deleteRule: .cascade, inverse: \RoutineItem.routine) var items: [RoutineItem] = []

    init(name: String, sort: Int) { self.name = name; self.sort = sort }

    var orderedItems: [RoutineItem] { items.sorted { $0.sort < $1.sort } }
}

@Model
final class RoutineItem {
    var routine: Routine?
    var exercise: Exercise?
    var sort: Int = 0
    var sets: Int = 3
    var repMin: Int?
    var repMax: Int?
    var restSeconds: Int?
    /// Même lettre = enchaînés sans repos.
    var superset: String?

    init(exercise: Exercise, sort: Int, sets: Int, repMin: Int? = nil, repMax: Int? = nil, restSeconds: Int? = nil) {
        self.exercise = exercise; self.sort = sort; self.sets = sets; self.repMin = repMin; self.repMax = repMax; self.restSeconds = restSeconds
    }
}

/// Une séance : en cours tant que `endedAt` est nil (une seule à la fois).
@Model
final class Workout {
    @Attribute(.unique) var uuid: UUID = UUID()
    var name: String = "Séance libre"
    var routine: Routine?
    var startedAt: Date = Date.now
    var endedAt: Date?
    var notes: String?
    @Relationship(deleteRule: .cascade, inverse: \WorkoutEntry.workout) var entries: [WorkoutEntry] = []

    init(name: String, routine: Routine?) { self.name = name; self.routine = routine }

    var orderedEntries: [WorkoutEntry] { entries.sorted { $0.order < $1.order } }
    var isActive: Bool { endedAt == nil }
    var duration: TimeInterval { (endedAt ?? .now).timeIntervalSince(startedAt) }

    var doneSets: [WorkoutSet] { entries.flatMap { $0.sets.filter(\.isDone) } }
    var workingSetCount: Int { doneSets.filter { $0.type.isWorking }.count }
    var volume: Double {
        entries.reduce(0) { sum, entry in
            sum + entry.doneSets.filter { $0.type.isWorking }.reduce(0) { $0 + Training.volume(kind: entry.kind, weight: $1.weight, reps: $1.reps) }
        }
    }
}

/// Un exercice dans une séance, avec ses objectifs du jour.
@Model
final class WorkoutEntry {
    var workout: Workout?
    var exercise: Exercise?
    var order: Int = 0
    var targetSets: Int = 3
    var repMin: Int = 8
    var repMax: Int = 12
    var restSeconds: Int = 120
    var superset: String?
    @Relationship(deleteRule: .cascade, inverse: \WorkoutSet.entry) var sets: [WorkoutSet] = []

    init(exercise: Exercise, order: Int, targetSets: Int, repMin: Int, repMax: Int, restSeconds: Int, superset: String? = nil) {
        self.exercise = exercise; self.order = order; self.targetSets = targetSets
        self.repMin = repMin; self.repMax = repMax; self.restSeconds = restSeconds; self.superset = superset
    }

    var kind: ExerciseKind { exercise?.kind ?? .weight }
    var orderedSets: [WorkoutSet] { sets.sorted { $0.index < $1.index } }
    var doneSets: [WorkoutSet] { orderedSets.filter(\.isDone) }
}

@Model
final class WorkoutSet {
    @Attribute(.unique) var uuid: UUID = UUID()
    var entry: WorkoutEntry?
    /// Position dans l'exercice (échauffements compris).
    var index: Int = 0
    /// Cardio : distance en km. Assisté : aide en kg. Poids du corps : lest.
    var weight: Double?
    /// Cardio : minutes. Durée : secondes.
    var reps: Int?
    var rpe: Double?
    var typeRaw: String = SetType.normal.rawValue
    var isDone: Bool = false
    var doneAt: Date?

    init(index: Int, weight: Double?, reps: Int?, type: SetType = .normal) {
        self.index = index; self.weight = weight; self.reps = reps; self.typeRaw = type.rawValue
    }

    var type: SetType { get { SetType(rawValue: typeRaw) ?? .normal } set { typeRaw = newValue.rawValue } }
    var record: SetRecord { SetRecord(weight: weight, reps: reps, rpe: rpe, type: type) }
}

@Model
final class BodyMetric {
    @Attribute(.unique) var uuid: UUID = UUID()
    var date: Date = Date.now
    var weightKg: Double?
    var waistCm: Double?
    var bodyFat: Double?
    var notes: String?

    init(date: Date, weightKg: Double?) { self.date = date; self.weightKg = weightKg }
}

enum FonteSchema {
    static var models: [any PersistentModel.Type] { [Exercise.self, Routine.self, RoutineItem.self, Workout.self, WorkoutEntry.self, WorkoutSet.self, BodyMetric.self] }
}
