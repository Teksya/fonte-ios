// La base SQLite du téléphone : création des tables (migrations), catalogue de départ, table Ciqual.
import Foundation
import GRDB
import FonteKit

final class AppDatabase: Sendable {
    static let shared = AppDatabase.open()

    let writer: any DatabaseWriter

    init(_ writer: any DatabaseWriter) throws {
        self.writer = writer
        try migrator.migrate(writer)
    }

    private static func open() -> AppDatabase {
        do {
            let folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            var config = Configuration()
            config.foreignKeysEnabled = true
            let queue = try DatabaseQueue(path: folder.appendingPathComponent("fonte.sqlite").path, configuration: config)
            let database = try AppDatabase(queue)
            try database.seedIfNeeded()
            return database
        } catch {
            fatalError("Base locale illisible : \(error)")
        }
    }

    /// Une base en mémoire, pour les aperçus et les tests.
    static func inMemory() throws -> AppDatabase {
        let database = try AppDatabase(DatabaseQueue())
        try database.seedIfNeeded()
        return database
    }

    // MARK: - Tables

    private var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        #if DEBUG
        migrator.eraseDatabaseOnSchemaChange = false
        #endif

        migrator.registerMigration("v1-entrainement") { db in
            try db.create(table: "exercise") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("uuid", .text).notNull().unique()
                t.column("name", .text).notNull()
                t.column("muscle", .text).notNull()
                t.column("equipment", .text).notNull()
                t.column("kind", .text).notNull()
                t.column("level", .text).notNull()
                t.column("restSeconds", .integer).notNull()
                t.column("repMin", .integer).notNull()
                t.column("repMax", .integer).notNull()
                t.column("incrementKg", .double).notNull()
                t.column("notes", .text)
                t.column("howto", .text)
                t.column("imageKey", .text)
                t.column("isCustom", .boolean).notNull().defaults(to: false)
                t.column("isArchived", .boolean).notNull().defaults(to: false)
            }
            try db.create(table: "routine") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("uuid", .text).notNull().unique()
                t.column("name", .text).notNull()
                t.column("notes", .text)
                t.column("sort", .integer).notNull()
                t.column("isArchived", .boolean).notNull().defaults(to: false)
            }
            try db.create(table: "routineItem") { t in
                t.autoIncrementedPrimaryKey("id")
                t.belongsTo("routine", onDelete: .cascade).notNull()
                t.belongsTo("exercise", onDelete: .cascade).notNull()
                t.column("sort", .integer).notNull()
                t.column("sets", .integer).notNull()
                t.column("repMin", .integer)
                t.column("repMax", .integer)
                t.column("restSeconds", .integer)
                t.column("superset", .text)
            }
            try db.create(table: "workout") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("uuid", .text).notNull().unique()
                t.column("name", .text).notNull()
                t.belongsTo("routine", onDelete: .setNull)
                t.column("startedAt", .datetime).notNull().indexed()
                t.column("endedAt", .datetime)
                t.column("notes", .text)
                t.column("avgHeartRate", .double)
                t.column("maxHeartRate", .double)
                t.column("activeKcal", .double)
            }
            try db.create(table: "workoutEntry") { t in
                t.autoIncrementedPrimaryKey("id")
                t.belongsTo("workout", onDelete: .cascade).notNull()
                t.belongsTo("exercise", onDelete: .cascade).notNull()
                t.column("position", .integer).notNull()
                t.column("targetSets", .integer).notNull()
                t.column("repMin", .integer).notNull()
                t.column("repMax", .integer).notNull()
                t.column("restSeconds", .integer).notNull()
                t.column("superset", .text)
            }
            try db.create(table: "workoutSet") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("uuid", .text).notNull().unique()
                t.belongsTo("entry", inTable: "workoutEntry", onDelete: .cascade).notNull()
                t.column("position", .integer).notNull()
                t.column("weight", .double)
                t.column("reps", .integer)
                t.column("rpe", .double)
                t.column("type", .text).notNull()
                t.column("isDone", .boolean).notNull().defaults(to: false)
                t.column("doneAt", .datetime)
                t.column("heartRate", .double)
            }
            try db.create(table: "bodyMetric") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("uuid", .text).notNull().unique()
                t.column("date", .datetime).notNull().indexed()
                t.column("weightKg", .double)
                t.column("waistCm", .double)
                t.column("bodyFat", .double)
                t.column("notes", .text)
                t.column("healthUUID", .text).unique()
            }
        }

        migrator.registerMigration("v2-nutrition") { db in
            try db.create(table: "food") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("ref", .text).notNull().unique()
                t.column("name", .text).notNull()
                t.column("search", .text).notNull()
                t.column("group", .text)
                t.column("kcal", .double).notNull()
                t.column("protein", .double).notNull()
                t.column("carbs", .double).notNull()
                t.column("fat", .double).notNull()
                t.column("isFavorite", .boolean).notNull().defaults(to: false)
            }
            try db.create(table: "foodEntry") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("uuid", .text).notNull().unique()
                t.column("day", .text).notNull().indexed()
                t.column("meal", .text)
                t.column("label", .text).notNull()
                t.column("kcal", .double)
                t.column("protein", .double)
                t.column("carbs", .double)
                t.column("fat", .double)
                t.column("foodRef", .text)
                t.column("grams", .double)
                t.column("createdAt", .datetime).notNull()
            }
            try db.create(table: "waterEntry") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("day", .text).notNull().indexed()
                t.column("ml", .integer).notNull()
                t.column("createdAt", .datetime).notNull()
            }
        }
        return migrator
    }

    // MARK: - Données de départ

    /// Ajoute les exercices du catalogue qui manquent (par nom), et la table Ciqual au premier lancement.
    func seedIfNeeded() throws {
        try writer.write { db in
            let existing = Set(try String.fetchAll(db, sql: "SELECT name FROM exercise"))
            for template in Catalog.exercises where !existing.contains(template.name) {
                var exercise = Exercise(template: template)
                try exercise.insert(db)
            }
            if try Food.filter(sql: "ref LIKE 'ciqual:%'").fetchCount(db) == 0 {
                try Self.importCiqual(db)
            }
        }
    }

    private struct CiqualFile: Decodable {
        let foods: [[CiqualValue]]
    }

    private enum CiqualValue: Decodable {
        case number(Double), text(String), null
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if c.decodeNil() { self = .null }
            else if let d = try? c.decode(Double.self) { self = .number(d) }
            else { self = .text(try c.decode(String.self)) }
        }
        var double: Double? { if case .number(let d) = self { d } else { nil } }
        var string: String? { if case .text(let s) = self { s } else { nil } }
    }

    /// La table Ciqual (Anses 2025) livrée avec l'app : [code, nom, groupe, sous-groupe, kcal, protéines, glucides, lipides, …].
    private static func importCiqual(_ db: Database) throws {
        guard let url = Bundle.main.url(forResource: "ciqual-2025", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(CiqualFile.self, from: data) else { return }
        for row in file.foods {
            guard row.count >= 8, let code = row[0].double, let name = row[1].string, let kcal = row[4].double else { continue }
            var food = Food(ref: "ciqual:\(Int(code))", name: name, search: Foods.searchable(name), group: row[2].string,
                            kcal: kcal, protein: row[5].double ?? 0, carbs: row[6].double ?? 0, fat: row[7].double ?? 0)
            try food.insert(db)
        }
    }

    /// Installe un programme tout fait comme rotation : les séances types déjà là sont archivées.
    func install(_ program: Program) throws {
        try writer.write { db in
            try db.execute(sql: "UPDATE routine SET isArchived = 1 WHERE isArchived = 0")
            let exercises = try Exercise.fetchAll(db)
            let byName = Dictionary(exercises.map { ($0.name, $0.id!) }, uniquingKeysWith: { first, _ in first })
            for (sort, spec) in program.routines.enumerated() {
                var routine = Routine(name: spec.name, sort: sort)
                try routine.insert(db)
                for (index, item) in spec.items.enumerated() {
                    guard let exerciseId = byName[item.exercise] else { continue }
                    var routineItem = RoutineItem(routineId: routine.id!, exerciseId: exerciseId, sort: index, sets: item.sets,
                                                  repMin: item.repMin, repMax: item.repMax, restSeconds: item.rest)
                    try routineItem.insert(db)
                }
            }
        }
    }
}
