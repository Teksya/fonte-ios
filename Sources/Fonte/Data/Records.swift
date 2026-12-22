// Les données de l'app, stockées sur le téléphone dans SQLite (GRDB).
// Même forme que les tables du serveur : `uuid` servira de client_id à la synchro.
import Foundation
import GRDB
import FonteKit

/// Ce que partagent tous les enregistrements : l'id SQLite, rempli à l'insertion.
protocol Record: Codable, Identifiable, Hashable, FetchableRecord, MutablePersistableRecord where ID == Int64? {
    var id: Int64? { get set }
}

extension Record {
    mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

struct Exercise: Record {
    var id: Int64?
    var uuid = UUID()
    var name: String
    var muscle: Muscle
    var equipment: Equipment
    var kind: ExerciseKind
    var level: Level = .debutant
    var restSeconds: Int
    var repMin: Int
    var repMax: Int
    var incrementKg: Double
    /// Note épinglée : réapparaît à chaque fois qu'on fait l'exercice.
    var notes: String?
    var howto: String?
    var imageKey: String?
    var isCustom = false
    var isArchived = false

    static let databaseTableName = "exercise"

    init(template t: ExerciseTemplate) {
        name = t.name; muscle = t.muscle; equipment = t.equipment; kind = t.kind; level = t.level
        restSeconds = t.rest; repMin = t.repMin; repMax = t.repMax; incrementKg = t.increment
        howto = t.howto; imageKey = t.imageKey
    }

    init(name: String, muscle: Muscle, equipment: Equipment, kind: ExerciseKind, restSeconds: Int, repMin: Int, repMax: Int, incrementKg: Double) {
        self.name = name; self.muscle = muscle; self.equipment = equipment; self.kind = kind
        self.restSeconds = restSeconds; self.repMin = repMin; self.repMax = repMax; self.incrementKg = incrementKg
        isCustom = true
    }

    /// L'identifiant de la photo, s'il y en a une (effacé sur le site, il arrive vide).
    var photoKey: String? { imageKey.flatMap { key in
        let trimmed = key.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    } }

    /// La photo d'un exercice de la base libre free-exercise-db, comme imageUrl() de src/enums.ts (« Barbell_Squat »).
    /// `frame` : 0 au départ du mouvement, 1 à l'arrivée.
    static func imageURL(key: String?, frame: Int = 0) -> URL? {
        guard let trimmed = key?.trimmingCharacters(in: .whitespaces), !trimmed.isEmpty,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: "https://raw.githubusercontent.com/yuhonas/free-exercise-db/main/exercises/\(encoded)/\(frame).jpg")
    }

    /// Les consignes, s'il y en a (une consigne effacée sur le site arrive vide).
    var howtoText: String? { howto.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } }
}

/// Une séance type (« Push », « Full body A »). Elles tournent dans l'ordre de `sort`.
struct Routine: Record {
    var id: Int64?
    var uuid = UUID()
    var name: String
    var notes: String?
    var sort: Int
    var isArchived = false
    static let databaseTableName = "routine"
}

struct RoutineItem: Record {
    var id: Int64?
    var routineId: Int64
    var exerciseId: Int64
    var sort: Int
    var sets: Int
    var repMin: Int?
    var repMax: Int?
    var restSeconds: Int?
    /// Même lettre = enchaînés sans repos.
    var superset: String?
    static let databaseTableName = "routineItem"
}

/// Une séance : en cours tant que `endedAt` est nil (une seule à la fois).
struct Workout: Record {
    var id: Int64?
    var uuid = UUID()
    var name: String
    var routineId: Int64?
    var startedAt = Date.now
    var endedAt: Date?
    var notes: String?
    /// Relevés d'Apple Santé à la fin de la séance (montre).
    var avgHeartRate: Double?
    var maxHeartRate: Double?
    var activeKcal: Double?
    /// Séance d'une semaine de décharge : charges allégées, ignorée pour proposer les charges suivantes.
    var isDeload = false
    static let databaseTableName = "workout"

    var duration: TimeInterval { (endedAt ?? .now).timeIntervalSince(startedAt) }
}

/// Un exercice dans une séance, avec ses objectifs du jour.
struct WorkoutEntry: Record {
    var id: Int64?
    var workoutId: Int64
    var exerciseId: Int64
    var position: Int
    var targetSets: Int
    var repMin: Int
    var repMax: Int
    var restSeconds: Int
    var superset: String?
    static let databaseTableName = "workoutEntry"
}

struct WorkoutSet: Record {
    var id: Int64?
    var uuid = UUID()
    var entryId: Int64
    /// Position dans l'exercice (échauffements compris).
    var position: Int
    /// Cardio : distance en km. Assisté : aide en kg. Poids du corps : lest.
    var weight: Double?
    /// Cardio : minutes. Durée : secondes.
    var reps: Int?
    var rpe: Double?
    var type: SetType = .normal
    var isDone = false
    var doneAt: Date?
    /// Fréquence cardiaque au moment de la série (Apple Santé).
    var heartRate: Double?
    static let databaseTableName = "workoutSet"

    var record: SetRecord { SetRecord(weight: weight, reps: reps, rpe: rpe, type: type) }

    /// Des reps (ou une durée) sont notées : sans elles, une série cochée ne compterait nulle part.
    var hasReps: Bool { (reps ?? 0) > 0 }
}

struct BodyMetric: Record {
    var id: Int64?
    var uuid = UUID()
    var date: Date
    var weightKg: Double?
    var waistCm: Double?
    var bodyFat: Double?
    var notes: String?
    /// Venue d'Apple Santé (pour ne pas la réimporter).
    var healthUUID: String?
    // Mensurations, en cm (le tour de taille est `waistCm`, plus haut).
    var neckCm: Double?
    var shouldersCm: Double?
    var chestCm: Double?
    var armCm: Double?
    var forearmCm: Double?
    var hipsCm: Double?
    var thighCm: Double?
    var calfCm: Double?
    static let databaseTableName = "bodyMetric"

    /// Les mensurations, de haut en bas, comme on les prend.
    static let parts: [(label: String, key: WritableKeyPath<BodyMetric, Double?>)] = [
        ("Cou", \.neckCm), ("Épaules", \.shouldersCm), ("Poitrine", \.chestCm), ("Bras (contracté)", \.armCm),
        ("Avant-bras", \.forearmCm), ("Tour de taille", \.waistCm), ("Hanches", \.hipsCm), ("Cuisse", \.thighCm), ("Mollet", \.calfCm),
    ]

    var hasMeasurement: Bool { Self.parts.contains { self[keyPath: $0.key] != nil } }
}

/// Un aliment de la table Ciqual, ou un produit scanné (valeurs pour 100 g).
struct Food: Record {
    var id: Int64?
    /// « ciqual:22010 », « off:3017620422003 », « mine:… ».
    var ref: String
    var name: String
    var search: String
    var group: String?
    var kcal: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var isFavorite = false
    /// Aliments à soi : la portion habituelle (« 1 barre », 40 g).
    var portionLabel: String?
    var portionGrams: Double?
    static let databaseTableName = "food"

    var per100: Macros { Macros(kcal: kcal, protein: protein, carbs: carbs, fat: fat) }
    var isMine: Bool { ref.hasPrefix("mine:") }

    /// Les portions proposées : celle de l'aliment à soi, puis les portions courantes (1 œuf, 1 pot…).
    var portions: [Foods.Portion] {
        var list: [Foods.Portion] = []
        if let portionLabel, let portionGrams, portionGrams > 0, !portionLabel.isEmpty {
            list.append(Foods.Portion(label: portionLabel, grams: portionGrams))
        }
        return list + Foods.portions(for: name).filter { p in !list.contains { $0.label == p.label } }
    }
}

/// Une recette (plat maison) : des ingrédients pesés, pour un nombre de portions.
struct Recipe: Record {
    var id: Int64?
    var uuid = UUID()
    var name: String
    var servings: Double = 1
    var notes: String?
    var createdAt = Date.now
    static let databaseTableName = "recipe"
}

struct RecipeItem: Record {
    var id: Int64?
    var recipeId: Int64
    var sort: Int
    var foodRef: String?
    var name: String
    var grams: Double
    var kcal: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    static let databaseTableName = "recipeItem"

    var per100: Macros { Macros(kcal: kcal, protein: protein, carbs: carbs, fat: fat) }
    var macros: Macros { Foods.amount(per100: per100, grams: grams) }
}

/// Une recette avec ses ingrédients et ses totaux.
struct RecipeDetail: Identifiable, Hashable {
    var recipe: Recipe
    var items: [RecipeItem]
    var id: Int64? { recipe.id }

    var totals: Macros { items.reduce(Macros()) { $0 + $1.macros } }
    var totalGrams: Double { items.reduce(0) { $0 + $1.grams } }
    var perServing: Macros {
        let n = max(recipe.servings, 0.5)
        let t = totals
        return Macros(kcal: t.kcal / n, protein: t.protein / n, carbs: t.carbs / n, fat: t.fat / n)
    }

    static func all(_ db: Database, matching term: String = "") throws -> [RecipeDetail] {
        let words = Foods.words(term)
        return try Recipe.order(sql: "name COLLATE NOCASE").fetchAll(db)
            .filter { recipe in words.allSatisfy { Foods.searchable(recipe.name).contains($0) } }
            .map { try load($0, db) }
    }

    static func load(_ recipe: Recipe, _ db: Database) throws -> RecipeDetail {
        RecipeDetail(recipe: recipe, items: try RecipeItem.filter(sql: "recipeId = ?", arguments: [recipe.id]).order(sql: "sort").fetchAll(db))
    }
}

/// Une ligne du journal du jour.
struct FoodEntry: Record {
    var id: Int64?
    var uuid = UUID()
    /// Jour local « 2026-12-15 ».
    var day: String
    var meal: Meal?
    var label: String
    var kcal: Double?
    var protein: Double?
    var carbs: Double?
    var fat: Double?
    var foodRef: String?
    var grams: Double?
    var createdAt = Date.now
    static let databaseTableName = "foodEntry"

    var macros: Macros { Macros(kcal: kcal ?? 0, protein: protein ?? 0, carbs: carbs ?? 0, fat: fat ?? 0) }
}

struct WaterEntry: Record {
    var id: Int64?
    var day: String
    var ml: Int
    var createdAt = Date.now
    static let databaseTableName = "waterEntry"
}

enum Day {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    static func key(_ date: Date = .now) -> String { formatter.string(from: date) }
    static func date(_ key: String) -> Date? { formatter.date(from: key) }
}
