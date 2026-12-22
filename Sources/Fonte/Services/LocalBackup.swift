// La sauvegarde complète sans compte : une copie de la base du téléphone (un fichier SQLite), avec les réglages.
// La restaurer remplace tout ce qui est sur le téléphone, en une seule écriture : si quelque chose échoue, rien ne change.
// Les photos de progression n'y sont pas (trop lourdes) ; la table Ciqual du téléphone reste celle de l'app.
import Foundation
import GRDB
import FonteKit

enum LocalBackup {
    /// Les tables recopiées, parents d'abord. `food` est à part : les aliments Ciqual ne se recopient pas.
    private static let tables = ["exercise", "routine", "routineItem", "workout", "workoutEntry", "workoutSet", "bodyMetric", "goal",
                                 "recipe", "recipeItem", "foodEntry", "waterEntry"]
    /// Les réglages recopiés. Pas le compte, ni les autorisations d'iOS : ils sont propres à chaque téléphone.
    private static let settings = ["bodyProfile", ReminderStore.key, DeloadPlan.weeksKey, DeloadPlan.startKey, "barWeight", "restBeeps", "aiFeatures",
                                   "trendMeasure", "exerciseTrendPeriod", "muscleBodyDays", "historyCalendar"]
    private static let settingsTable = "backupSetting"

    /// Ce que contient une sauvegarde, à montrer avant de la restaurer.
    struct Summary: Hashable {
        var workouts: Int
        var routines: Int
        var foodEntries: Int
        var lastWorkout: Date?
    }

    enum Failure: LocalizedError {
        case notABackup, newerApp
        var errorDescription: String? {
            switch self {
            case .notABackup: String(localized: "Ce fichier n'est pas une sauvegarde de Fonte, ou il est abîmé.")
            case .newerApp: String(localized: "Cette sauvegarde vient d'une version plus récente de Fonte. Mets l'app à jour, puis réessaie.")
            }
        }
    }

    // MARK: - Sauvegarder

    /// Écrit la sauvegarde dans le dossier temporaire, prête à partager.
    static func create(from database: AppDatabase = .shared) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Export", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "fonte-sauvegarde-\(Day.key()).sqlite")
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        let copy = try DatabaseQueue(path: file.path)
        try database.writer.backup(to: copy)
        try copy.write { db in
            try db.execute(sql: "CREATE TABLE \(settingsTable) (key TEXT PRIMARY KEY, value BLOB NOT NULL)")
            for key in settings {
                guard let value = UserDefaults.standard.object(forKey: key) else { continue }
                let data = try PropertyListSerialization.data(fromPropertyList: ["value": value], format: .binary, options: 0)
                try db.execute(sql: "INSERT INTO \(settingsTable) (key, value) VALUES (?, ?)", arguments: [key, data])
            }
        }
        try copy.close()
        return file
    }

    // MARK: - Lire

    /// Recopie le fichier choisi, vérifie que c'est une sauvegarde lisible, et la met au format de cette version.
    /// On garde la copie : elle sert à restaurer après l'accord.
    static func open(_ picked: URL) throws -> (file: URL, summary: Summary) {
        let access = picked.startAccessingSecurityScopedResource()
        defer { if access { picked.stopAccessingSecurityScopedResource() } }
        let file = FileManager.default.temporaryDirectory.appending(path: "restauration-\(UUID().uuidString).sqlite")
        try FileManager.default.copyItem(at: picked, to: file)
        do {
            return (file, try summary(of: file))
        } catch {
            try? FileManager.default.removeItem(at: file)
            // SQLite refuse un fichier qui n'est pas une base, ou une base abîmée.
            if error is DatabaseError { throw Failure.notABackup }
            throw error
        }
    }

    private static func summary(of file: URL) throws -> Summary {
        let queue = try DatabaseQueue(path: file.path)
        defer { try? queue.close() }
        let known = Set(AppDatabase.migrations.migrations)
        let applied = try queue.read { db -> Set<String> in
            guard try db.tableExists("grdb_migrations"), try db.tableExists("workout"), try db.tableExists("exercise") else { throw Failure.notABackup }
            return try Set(String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations"))
        }
        guard !applied.isEmpty else { throw Failure.notABackup }
        guard applied.isSubset(of: known) else { throw Failure.newerApp }
        // Une sauvegarde d'une ancienne version passe par les mêmes migrations que l'app.
        try AppDatabase.migrations.migrate(queue)
        return try queue.read { db in
            guard try String.fetchOne(db, sql: "PRAGMA quick_check") == "ok" else { throw Failure.notABackup }
            return Summary(workouts: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout WHERE endedAt IS NOT NULL") ?? 0,
                           routines: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM routine WHERE isArchived = 0") ?? 0,
                           foodEntries: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM foodEntry") ?? 0,
                           lastWorkout: try Date.fetchOne(db, sql: "SELECT MAX(startedAt) FROM workout WHERE endedAt IS NOT NULL"))
        }
    }

    // MARK: - Restaurer

    /// Remplace les données du téléphone par celles de la sauvegarde ouverte.
    static func restore(_ file: URL, into database: AppDatabase = .shared) throws {
        let queue = try DatabaseQueue(path: file.path)
        defer { try? queue.close() }
        let content = try queue.read { db in
            (tables: try tables.map { try Content(table: $0, db) },
             foods: try Content(table: "food", where: "ref NOT LIKE 'ciqual:%'", db),
             favorites: try String.fetchAll(db, sql: "SELECT ref FROM food WHERE isFavorite AND ref LIKE 'ciqual:%'"),
             settings: try db.tableExists(settingsTable) ? Row.fetchAll(db, sql: "SELECT key, value FROM \(settingsTable)") : [])
        }
        try database.writer.write { db in
            // Comme pendant une synchro : les déclencheurs ne notent ni ces suppressions ni ces ajouts.
            try db.execute(sql: "UPDATE syncState SET applying = 1")
            for table in tables.reversed() { try db.execute(sql: "DELETE FROM \"\(table)\"") }
            try db.execute(sql: "DELETE FROM food WHERE ref NOT LIKE 'ciqual:%'")
            try db.execute(sql: "DELETE FROM syncDeletion")
            for table in content.tables { try table.insert(db) }
            // Sans leur id : il peut déjà servir à un aliment Ciqual de ce téléphone. Le journal les retrouve par `ref`.
            try content.foods.insert(db, dropping: "id")
            try db.execute(sql: "UPDATE food SET isFavorite = 0 WHERE isFavorite AND ref LIKE 'ciqual:%'")
            for ref in content.favorites { try db.execute(sql: "UPDATE food SET isFavorite = 1 WHERE ref = ?", arguments: [ref]) }
            try db.execute(sql: "UPDATE syncState SET applying = 0")
        }
        // Les réglages en dernier : la base est restaurée, un réglage illisible n'y change rien.
        // Ceux que la sauvegarde n'a pas reviennent à leur valeur de départ : elle remplace tout.
        for key in settings { UserDefaults.standard.removeObject(forKey: key) }
        for row in content.settings {
            let key: String = row["key"]
            let data: Data = row["value"]
            guard settings.contains(key), let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
                  let value = (plist as? [String: Any])?["value"] else { continue }
            UserDefaults.standard.set(value, forKey: key)
        }
        // Les exercices ajoutés au catalogue depuis la sauvegarde.
        try database.seedIfNeeded()
    }

    /// Les lignes d'une table, colonne par colonne : recopiées telles quelles, dates de modification comprises.
    private struct Content {
        let table: String
        let columns: [String]
        let rows: [[DatabaseValue]]

        init(table: String, where condition: String = "1", _ db: Database) throws {
            let columns = try db.columns(in: table).map(\.name)
            self.table = table
            self.columns = columns
            rows = try Row.fetchAll(db, sql: "SELECT * FROM \"\(table)\" WHERE \(condition)").map { row in
                columns.map { row[$0] as DatabaseValue }
            }
        }

        func insert(_ db: Database, dropping dropped: String? = nil) throws {
            let kept = columns.indices.filter { columns[$0] != dropped }
            let names = kept.map { "\"\(columns[$0])\"" }.joined(separator: ", ")
            let marks = kept.map { _ in "?" }.joined(separator: ", ")
            let statement = try db.makeStatement(sql: "INSERT INTO \"\(table)\" (\(names)) VALUES (\(marks))")
            for row in rows { try statement.execute(arguments: StatementArguments(kept.map { row[$0] })) }
        }
    }
}
