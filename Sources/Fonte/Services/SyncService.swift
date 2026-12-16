// Synchro avec le compte du site (fonte.nullpoint.fr) : séances, programmes, exercices, mesures, journal, aliments perso.
// Une seule requête : on envoie ce qui a changé sur le téléphone depuis la dernière synchro, on reçoit ce qui a changé
// sur le site. Les lignes se reconnaissent par leur uuid ; la modification la plus récente gagne (le site tranche).
// Le site est la référence ; le téléphone en garde une copie qui marche sans réseau. La synchro part toute seule :
// à chaque changement, au retour du réseau, toutes les 5 min app ouverte, et de temps en temps app fermée.
// L'eau et les réglages restent sur le téléphone.
import Foundation
import SwiftUI
import GRDB
import Network
import BackgroundTasks
import Security
import AuthenticationServices
import FonteKit

@MainActor
@Observable
final class SyncService {
    static let shared = SyncService()
    /// Le site par défaut. Qui héberge son propre Fonte règle le sien, sans compte connecté (`setServer`).
    nonisolated static let defaultServer = URL(string: "https://fonte.nullpoint.fr")!
    nonisolated static var server: URL {
        UserDefaults.standard.string(forKey: Keys.server).flatMap(URL.init(string:)) ?? defaultServer
    }
    /// Copie observée de `server`, pour les vues.
    private(set) var serverURL = SyncService.server
    var serverLabel: String { (serverURL.host() ?? "") + (serverURL.port.map { ":\($0)" } ?? "") }

    private(set) var isConnected = Keychain.token != nil
    private(set) var isSyncing = false
    private(set) var lastError: String?
    /// Pas de réseau (ou le site injoignable) : les changements attendent.
    private(set) var isOffline = false
    /// Changements du téléphone pas encore envoyés.
    private(set) var pending = 0
    var lastSync: Date? { UserDefaults.standard.object(forKey: Keys.lastSync) as? Date }
    nonisolated static var lastPush: Date? { UserDefaults.standard.object(forKey: Keys.lastPush) as? Date }

    private var started = false
    private var resetting = false
    private var networkUp = true
    private var monitor: NWPathMonitor?
    private var observation: AnyDatabaseCancellable?
    private var debounce: Task<Void, Never>?
    nonisolated static let backgroundID = "fr.fonte.app.sync"

    private enum Keys {
        static let cursor = "sync.cursor"
        static let lastPush = "sync.lastPush"
        static let lastSync = "sync.lastSync"
        static let server = "sync.server"
    }

    /// « mon-fonte.fr » ou une adresse complète ; vide pour revenir au site par défaut. Faux si ce n'est pas
    /// une adresse https, ou si un compte est connecté (son jeton ne vaut que pour son serveur).
    func setServer(_ text: String) -> Bool {
        guard !isConnected else { return false }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            UserDefaults.standard.removeObject(forKey: Keys.server)
        } else {
            guard let parsed = URLComponents(string: text.contains("://") ? text : "https://" + text),
                  parsed.scheme?.lowercased() == "https", let host = parsed.host, !host.isEmpty else { return false }
            var clean = URLComponents()
            clean.scheme = "https"
            clean.host = host.lowercased()
            clean.port = parsed.port
            guard let url = clean.url else { return false }
            UserDefaults.standard.set(url == Self.defaultServer ? nil : url.absoluteString, forKey: Keys.server)
        }
        serverURL = Self.server
        return true
    }

    // MARK: - Compte

    /// Ouvre la page de connexion du site ; il renvoie un jeton à `fonte://connexion?token=…`.
    func connect(with session: WebAuthenticationSession) async {
        lastError = nil
        do {
            let url = Self.server.appending(path: "ios/connexion")
            let callback = try await session.authenticate(using: url, callbackURLScheme: "fonte", preferredBrowserSession: .shared)
            guard let token = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "token" })?.value else {
                lastError = String(localized: "Le site n'a pas renvoyé de jeton.")
                return
            }
            Keychain.token = token
            // Nouveau compte : tout repart, dans les deux sens.
            UserDefaults.standard.removeObject(forKey: Keys.cursor)
            UserDefaults.standard.removeObject(forKey: Keys.lastPush)
            isConnected = true
            await sync()
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Oublie le compte (le jeton est aussi retiré du site). Les données restent sur le téléphone.
    func disconnect() async {
        if let token = Keychain.token {
            var request = URLRequest(url: Self.server.appending(path: "api/ios/token"))
            request.httpMethod = "DELETE"
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            _ = try? await URLSession.shared.data(for: request)
        }
        forget()
    }

    private func forget() {
        Keychain.token = nil
        for key in [Keys.cursor, Keys.lastPush, Keys.lastSync] { UserDefaults.standard.removeObject(forKey: key) }
        isConnected = false
    }

    // MARK: - Synchro automatique

    /// À lancer une fois, à l'ouverture de l'app.
    func start() {
        guard !started else { return }
        started = true
        // Retour du réseau : on envoie ce qui attendait.
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            Task { @MainActor in
                let service = SyncService.shared
                let up = path.status == .satisfied
                let back = up && !service.networkUp
                service.networkUp = up
                if !up { service.isOffline = true }
                if back { await service.syncIfConnected() }
            }
        }
        monitor.start(queue: .global(qos: .utility))
        self.monitor = monitor
        // Un changement sur le téléphone : on envoie 3 s plus tard (le temps de finir la saisie).
        observation = ValueObservation
            .tracking { db in try SyncMapper.pendingCount(db, since: SyncService.lastPush) }
            .start(in: AppDatabase.shared.writer, onError: { _ in }) { count in
                MainActor.assumeIsolated { SyncService.shared.localChange(count) }
            }
        // Ce qui change sur le site arrive aussi quand on ne touche à rien.
        Task {
            while true {
                try? await Task.sleep(for: .seconds(300))
                if UIApplication.shared.applicationState == .active { await syncIfConnected() }
            }
        }
    }

    private func localChange(_ count: Int) {
        pending = count
        guard isConnected, count > 0 else { return }
        debounce?.cancel()
        debounce = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled, pending > 0 { await sync() }
        }
    }

    /// App fermée : iOS réveille l'app de temps en temps pour une synchro (il choisit le moment).
    nonisolated static func registerBackgroundRefresh() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: backgroundID, using: nil) { task in
            let work = Task { @MainActor in
                await SyncService.shared.syncIfConnected()
                SyncService.scheduleBackgroundRefresh()
                task.setTaskCompleted(success: true)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    nonisolated static func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: backgroundID)
        request.earliestBeginDate = .now.addingTimeInterval(30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    // MARK: - Synchro

    func syncIfConnected() async {
        if isConnected { await sync() }
    }

    func sync() async {
        guard let token = Keychain.token, !isSyncing, networkUp else { return }
        isSyncing = true
        lastError = nil
        defer { isSyncing = false }
        let startedAt = Date.now
        let defaults = UserDefaults.standard
        let lastPush = defaults.object(forKey: Keys.lastPush) as? Date
        do {
            let database = AppDatabase.shared
            var (payload, lastDeletion) = try await database.writer.read { db in try SyncMapper.changes(db, since: lastPush) }
            payload.since = defaults.string(forKey: Keys.cursor)

            var request = URLRequest(url: Self.server.appending(path: "api/ios/sync"))
            request.httpMethod = "POST"
            request.timeoutInterval = 120
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try SyncMapper.encoder.encode(payload)
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 {
                forget()
                lastError = String(localized: "Le site ne reconnaît plus ce téléphone. Reconnecte ton compte.")
                return
            }
            guard status == 200 else { throw SyncError.server(status) }
            let received = try SyncMapper.decoder.decode(SyncBatch.self, from: data)
            if received.reset == true {
                // Tout renvoyer, et tout recevoir : le site fusionne par uuid et par nom (première synchro).
                defaults.removeObject(forKey: Keys.cursor)
                defaults.removeObject(forKey: Keys.lastPush)
                guard !resetting else { throw SyncError.server(409) }
                resetting = true
                isSyncing = false
                await sync()
                resetting = false
                return
            }
            try await database.writer.write { db in
                try SyncMapper.apply(received, db, editedAfter: startedAt)
                try db.execute(sql: "DELETE FROM syncDeletion WHERE id <= ?", arguments: [lastDeletion])
            }
            defaults.set(received.cursor, forKey: Keys.cursor)
            defaults.set(startedAt, forKey: Keys.lastPush)
            defaults.set(Date.now, forKey: Keys.lastSync)
            isOffline = false
            pending = (try? await database.writer.read { db in try SyncMapper.pendingCount(db, since: startedAt) }) ?? 0
        } catch let error as URLError where Self.offlineErrors.contains(error.code) {
            // Pas de réseau : rien de grave, ça repart au retour du réseau.
            isOffline = true
        } catch {
            lastError = error.localizedDescription
        }
    }
}

extension SyncService {
    static let offlineErrors: Set<URLError.Code> = [
        .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost,
        .dataNotAllowed, .internationalRoamingOff, .secureConnectionFailed,
    ]
}

enum SyncError: LocalizedError {
    case server(Int)
    var errorDescription: String? {
        switch self {
        case .server(let status): String(localized: "Le site a répondu par une erreur (\(status)). Réessaie plus tard.")
        }
    }
}

// MARK: - Ce qui circule (mêmes noms que le site, en snake_case)

struct SyncBatch: Codable {
    var since: String?
    var cursor: String?
    var exercises: [ExerciseDTO]?
    var routines: [RoutineDTO]?
    var workouts: [WorkoutDTO]?
    var bodyMetrics: [BodyMetricDTO]?
    var foodEntries: [FoodEntryDTO]?
    var myFoods: [MyFoodDTO]?
    var deleted: [DeletionDTO]?
    /// Le site ne connaît pas notre curseur (serveur remis à neuf) : il n'a rien appliqué, on repart de zéro.
    var reset: Bool?
}

struct ExerciseDTO: Codable {
    var uuid: UUID
    var name: String
    var muscle: String?
    var equipment: String?
    var kind: String?
    var level: String?
    var restSeconds: Int?
    var repMin: Int?
    var repMax: Int?
    var incrementKg: Double?
    var notes: String?
    var howto: String?
    var imageKey: String?
    var isArchived: Bool?
    var updatedAt: Date?
}

struct RoutineDTO: Codable {
    struct Item: Codable {
        var exerciseUuid: UUID?
        var sort: Int?
        var sets: Int?
        var repMin: Int?
        var repMax: Int?
        var restSeconds: Int?
        var superset: String?
    }
    var uuid: UUID
    var name: String
    var notes: String?
    var sort: Int?
    var isArchived: Bool?
    var updatedAt: Date?
    var items: [Item]?
}

struct WorkoutDTO: Codable {
    struct Entry: Codable {
        var exerciseUuid: UUID?
        var position: Int?
        var targetSets: Int?
        var repMin: Int?
        var repMax: Int?
        var restSeconds: Int?
        var superset: String?
        var sets: [SetDTO]?
    }
    struct SetDTO: Codable {
        var uuid: UUID?
        var position: Int?
        var weight: Double?
        var reps: Int?
        var rpe: Double?
        var heartRate: Double?
        var type: String?
        var doneAt: Date?
    }
    var uuid: UUID
    var routineUuid: UUID?
    var name: String?
    var startedAt: Date
    var endedAt: Date?
    var notes: String?
    var updatedAt: Date?
    var entries: [Entry]?
}

struct BodyMetricDTO: Codable {
    var uuid: UUID
    var date: String
    var weightKg: Double?
    var waistCm: Double?
    var bodyFat: Double?
    var notes: String?
    /// Absent avec un serveur qui ne connaît pas les mensurations : on ne touche alors pas à celles du téléphone.
    var measurements: Measurements?
    var updatedAt: Date?

    struct Measurements: Codable {
        var neckCm, shouldersCm, chestCm, armCm, forearmCm, hipsCm, thighCm, calfCm: Double?
    }
}

struct FoodEntryDTO: Codable {
    var uuid: UUID
    var date: String
    var meal: String?
    var label: String
    var kcal: Double?
    var protein: Double?
    var carbs: Double?
    var fat: Double?
    var createdAt: Date?
    var updatedAt: Date?
}

struct MyFoodDTO: Codable {
    var uuid: UUID
    var name: String
    var kcal: Double?
    var protein: Double?
    var carbs: Double?
    var fat: Double?
    var updatedAt: Date?
}

struct DeletionDTO: Codable {
    var kind: String
    var uuid: String
}

// MARK: - Base locale ↔ ce qui circule

enum SyncMapper {
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true)))
        }
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            if let date = try? Date(text, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true)) { return date }
            if let date = try? Date(text, strategy: .iso8601) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Date illisible : \(text)"))
        }
        return decoder
    }()

    /// Les lignes d'une table modifiées depuis `since` (toutes à la première synchro), avec leur date de modification.
    private static func changed<R: Record>(_ type: R.Type, _ db: Database, since: Date?, where condition: String = "1") throws -> [(R, Date)] {
        let rows = try Row.fetchAll(db, sql: "SELECT * FROM \(R.databaseTableName) WHERE \(condition) AND (? IS NULL OR updatedAt > ?)", arguments: [since, since])
        return try rows.map { (try R(row: $0), $0["updatedAt"] ?? .now) }
    }

    /// Le nombre de changements du téléphone pas encore envoyés.
    static func pendingCount(_ db: Database, since: Date?) throws -> Int {
        let changed = "(? IS NULL OR updatedAt > ?)"
        let sql = """
            SELECT (SELECT count(*) FROM exercise WHERE \(changed)) + (SELECT count(*) FROM routine WHERE \(changed))
                + (SELECT count(*) FROM workout WHERE endedAt IS NOT NULL AND \(changed)) + (SELECT count(*) FROM bodyMetric WHERE \(changed))
                + (SELECT count(*) FROM foodEntry WHERE \(changed)) + (SELECT count(*) FROM food WHERE ref LIKE 'mine:%' AND \(changed))
                + (SELECT count(*) FROM syncDeletion)
            """
        let arguments = StatementArguments(Array(repeating: since as (any DatabaseValueConvertible)?, count: 12))
        return try Int.fetchOne(db, sql: sql, arguments: arguments) ?? 0
    }

    /// Ce qui a changé sur le téléphone, et l'id de la dernière suppression envoyée.
    static func changes(_ db: Database, since: Date?) throws -> (SyncBatch, Int64) {
        var batch = SyncBatch()
        let exerciseUUIDs = Dictionary(try Exercise.fetchAll(db).map { ($0.id!, $0.uuid) }, uniquingKeysWith: { a, _ in a })
        let routineUUIDs = Dictionary(try Routine.fetchAll(db).map { ($0.id!, $0.uuid) }, uniquingKeysWith: { a, _ in a })

        batch.exercises = try changed(Exercise.self, db, since: since).map { x, updatedAt in
            ExerciseDTO(uuid: x.uuid, name: x.name, muscle: x.muscle.rawValue, equipment: x.equipment.rawValue, kind: x.kind.rawValue,
                        level: x.level.rawValue, restSeconds: x.restSeconds, repMin: x.repMin, repMax: x.repMax, incrementKg: x.incrementKg,
                        notes: x.notes, howto: x.howto, imageKey: x.imageKey, isArchived: x.isArchived, updatedAt: updatedAt)
        }
        batch.routines = try changed(Routine.self, db, since: since).map { r, updatedAt in
            let items = try RoutineItem.filter(sql: "routineId = ?", arguments: [r.id]).order(sql: "sort").fetchAll(db)
            return RoutineDTO(uuid: r.uuid, name: r.name, notes: r.notes, sort: r.sort, isArchived: r.isArchived, updatedAt: updatedAt,
                              items: items.map { i in
                                  .init(exerciseUuid: exerciseUUIDs[i.exerciseId], sort: i.sort, sets: i.sets, repMin: i.repMin, repMax: i.repMax,
                                        restSeconds: i.restSeconds, superset: i.superset)
                              })
        }
        // La séance en cours reste sur le téléphone : elle part une fois terminée.
        batch.workouts = try changed(Workout.self, db, since: since, where: "endedAt IS NOT NULL").map { w, updatedAt in
            let entries = try WorkoutEntry.filter(sql: "workoutId = ?", arguments: [w.id]).order(sql: "position").fetchAll(db)
            return WorkoutDTO(uuid: w.uuid, routineUuid: w.routineId.flatMap { routineUUIDs[$0] }, name: w.name, startedAt: w.startedAt,
                              endedAt: w.endedAt, notes: w.notes, updatedAt: updatedAt, entries: try entries.map { e in
                                  let sets = try WorkoutSet.filter(sql: "entryId = ? AND isDone", arguments: [e.id]).order(sql: "position").fetchAll(db)
                                  return .init(exerciseUuid: exerciseUUIDs[e.exerciseId], position: e.position, targetSets: e.targetSets,
                                               repMin: e.repMin, repMax: e.repMax, restSeconds: e.restSeconds, superset: e.superset,
                                               sets: sets.map { s in
                                                   .init(uuid: s.uuid, position: s.position, weight: s.weight, reps: s.reps, rpe: s.rpe,
                                                         heartRate: s.heartRate, type: s.type.rawValue, doneAt: s.doneAt ?? w.startedAt)
                                               })
                              })
        }
        batch.bodyMetrics = try changed(BodyMetric.self, db, since: since).map { m, updatedAt in
            BodyMetricDTO(uuid: m.uuid, date: Day.key(m.date), weightKg: m.weightKg, waistCm: m.waistCm, bodyFat: m.bodyFat, notes: m.notes,
                          measurements: .init(neckCm: m.neckCm, shouldersCm: m.shouldersCm, chestCm: m.chestCm, armCm: m.armCm,
                                              forearmCm: m.forearmCm, hipsCm: m.hipsCm, thighCm: m.thighCm, calfCm: m.calfCm),
                          updatedAt: updatedAt)
        }
        batch.foodEntries = try changed(FoodEntry.self, db, since: since).map { f, updatedAt in
            FoodEntryDTO(uuid: f.uuid, date: f.day, meal: f.meal?.rawValue, label: f.label, kcal: f.kcal, protein: f.protein, carbs: f.carbs,
                         fat: f.fat, createdAt: f.createdAt, updatedAt: updatedAt)
        }
        batch.myFoods = try changed(Food.self, db, since: since, where: "ref LIKE 'mine:%'").compactMap { f, updatedAt in
            guard let uuid = UUID(uuidString: String(f.ref.dropFirst(5))) else { return nil }
            return MyFoodDTO(uuid: uuid, name: f.name, kcal: f.kcal, protein: f.protein, carbs: f.carbs, fat: f.fat, updatedAt: updatedAt)
        }
        let deletions = try Row.fetchAll(db, sql: "SELECT id, kind, uuid FROM syncDeletion ORDER BY id")
        batch.deleted = deletions.map { DeletionDTO(kind: $0["kind"], uuid: $0["uuid"]) }
        return (batch, deletions.last?["id"] ?? 0)
    }

    /// Applique ce que le site envoie. Une ligne modifiée sur le téléphone pendant la synchro est gardée (elle partira la prochaine fois).
    static func apply(_ batch: SyncBatch, _ db: Database, editedAfter startedAt: Date) throws {
        try db.execute(sql: "UPDATE syncState SET applying = 1")

        func editedLocally(_ table: String, _ id: Int64?) throws -> Bool {
            guard let id, let date = try Date.fetchOne(db, sql: "SELECT updatedAt FROM \(table) WHERE id = ?", arguments: [id]) else { return false }
            return date > startedAt
        }
        func stamp(_ table: String, _ id: Int64?, _ date: Date?) throws {
            try db.execute(sql: "UPDATE \(table) SET updatedAt = ? WHERE id = ?", arguments: [date ?? .now, id])
        }

        for x in batch.exercises ?? [] {
            var exercise = try Exercise.filter(Column("uuid") == x.uuid).fetchOne(db)
                ?? Exercise.filter(sql: "name = ? COLLATE NOCASE", arguments: [x.name]).fetchOne(db)
            if try editedLocally("exercise", exercise?.id) { continue }
            let isCatalog = Catalog.exercises.contains { $0.name == x.name }
            var e = exercise ?? Exercise(name: x.name, muscle: .autre, equipment: .autre, kind: .weight, restSeconds: 120, repMin: 8, repMax: 12, incrementKg: 2.5)
            if exercise == nil { e.isCustom = !isCatalog }
            e.uuid = x.uuid
            e.name = x.name
            e.muscle = x.muscle.flatMap(Muscle.init(rawValue:)) ?? e.muscle
            e.equipment = x.equipment.flatMap(Equipment.init(rawValue:)) ?? e.equipment
            e.kind = x.kind.flatMap(ExerciseKind.init(rawValue:)) ?? e.kind
            e.level = x.level.flatMap(Level.init(rawValue:)) ?? e.level
            e.restSeconds = x.restSeconds ?? e.restSeconds
            e.repMin = x.repMin ?? e.repMin
            e.repMax = x.repMax ?? e.repMax
            e.incrementKg = x.incrementKg ?? e.incrementKg
            e.notes = x.notes
            e.howto = x.howto ?? e.howto
            e.imageKey = x.imageKey ?? e.imageKey
            e.isArchived = x.isArchived ?? false
            try e.save(db)
            exercise = e
            try stamp("exercise", exercise?.id, x.updatedAt)
        }
        let exerciseIds = Dictionary(try Exercise.fetchAll(db).map { ($0.uuid, $0.id!) }, uniquingKeysWith: { a, _ in a })

        for r in batch.routines ?? [] {
            let existing = try Routine.filter(Column("uuid") == r.uuid).fetchOne(db)
                ?? Routine.filter(sql: "name = ? COLLATE NOCASE", arguments: [r.name]).fetchOne(db)
            if try editedLocally("routine", existing?.id) { continue }
            var routine = existing ?? Routine(name: r.name, sort: r.sort ?? 0)
            routine.uuid = r.uuid
            routine.name = r.name
            routine.notes = r.notes
            routine.sort = r.sort ?? routine.sort
            routine.isArchived = r.isArchived ?? false
            try routine.save(db)
            try RoutineItem.filter(sql: "routineId = ?", arguments: [routine.id]).deleteAll(db)
            for (index, item) in (r.items ?? []).enumerated() {
                guard let uuid = item.exerciseUuid, let exerciseId = exerciseIds[uuid] else { continue }
                var line = RoutineItem(routineId: routine.id!, exerciseId: exerciseId, sort: item.sort ?? index, sets: item.sets ?? 3,
                                       repMin: item.repMin, repMax: item.repMax, restSeconds: item.restSeconds, superset: item.superset)
                try line.insert(db)
            }
            try stamp("routine", routine.id, r.updatedAt)
        }
        let routineIds = Dictionary(try Routine.fetchAll(db).map { ($0.uuid, $0.id!) }, uniquingKeysWith: { a, _ in a })
        let exercises = Dictionary(try Exercise.fetchAll(db).map { ($0.id!, $0) }, uniquingKeysWith: { a, _ in a })

        for w in batch.workouts ?? [] {
            let existing = try Workout.filter(Column("uuid") == w.uuid).fetchOne(db)
            // La séance en cours n'est jamais remplacée.
            if let existing, existing.endedAt == nil { continue }
            if try editedLocally("workout", existing?.id) { continue }
            var workout = existing ?? Workout(name: w.name ?? "Séance")
            workout.uuid = w.uuid
            workout.name = w.name ?? workout.name
            workout.routineId = w.routineUuid.flatMap { routineIds[$0] }
            workout.startedAt = w.startedAt
            workout.endedAt = w.endedAt ?? w.startedAt
            workout.notes = w.notes
            try workout.save(db)
            try WorkoutEntry.filter(sql: "workoutId = ?", arguments: [workout.id]).deleteAll(db)
            for (position, e) in (w.entries ?? []).enumerated() {
                guard let uuid = e.exerciseUuid, let exerciseId = exerciseIds[uuid], let exercise = exercises[exerciseId] else { continue }
                var entry = WorkoutEntry(workoutId: workout.id!, exerciseId: exerciseId, position: position, targetSets: e.targetSets ?? (e.sets?.count ?? 3),
                                         repMin: e.repMin ?? exercise.repMin, repMax: e.repMax ?? exercise.repMax,
                                         restSeconds: e.restSeconds ?? exercise.restSeconds, superset: e.superset)
                try entry.insert(db)
                for (index, s) in (e.sets ?? []).enumerated() {
                    var set = WorkoutSet(uuid: s.uuid ?? UUID(), entryId: entry.id!, position: index, weight: s.weight, reps: s.reps, rpe: s.rpe,
                                         type: s.type.flatMap(SetType.init(rawValue:)) ?? .normal, isDone: true, doneAt: s.doneAt ?? w.startedAt,
                                         heartRate: s.heartRate)
                    try set.insert(db)
                }
            }
            try stamp("workout", workout.id, w.updatedAt)
        }

        for m in batch.bodyMetrics ?? [] {
            let existing = try BodyMetric.filter(Column("uuid") == m.uuid).fetchOne(db)
            if try editedLocally("bodyMetric", existing?.id) { continue }
            var metric = existing ?? BodyMetric(date: .now)
            // Même jour : on garde l'heure de la pesée.
            if existing == nil || Day.key(metric.date) != m.date {
                metric.date = Day.date(m.date).flatMap { Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: $0) } ?? .now
            }
            metric.uuid = m.uuid
            metric.weightKg = m.weightKg
            metric.waistCm = m.waistCm
            metric.bodyFat = m.bodyFat
            metric.notes = m.notes
            if let x = m.measurements {
                metric.neckCm = x.neckCm; metric.shouldersCm = x.shouldersCm; metric.chestCm = x.chestCm; metric.armCm = x.armCm
                metric.forearmCm = x.forearmCm; metric.hipsCm = x.hipsCm; metric.thighCm = x.thighCm; metric.calfCm = x.calfCm
            }
            try metric.save(db)
            try stamp("bodyMetric", metric.id, m.updatedAt)
        }

        for f in batch.foodEntries ?? [] {
            let existing = try FoodEntry.filter(Column("uuid") == f.uuid).fetchOne(db)
            if try editedLocally("foodEntry", existing?.id) { continue }
            var entry = existing ?? FoodEntry(uuid: f.uuid, day: f.date, label: f.label, createdAt: f.createdAt ?? .now)
            entry.day = f.date
            entry.meal = f.meal.flatMap(Meal.init(rawValue:))
            entry.label = f.label
            entry.kcal = f.kcal
            entry.protein = f.protein
            entry.carbs = f.carbs
            entry.fat = f.fat
            try entry.save(db)
            try stamp("foodEntry", entry.id, f.updatedAt)
        }

        for f in batch.myFoods ?? [] {
            let ref = "mine:\(f.uuid.uuidString)"
            let existing = try Food.filter(sql: "ref = ? COLLATE NOCASE", arguments: [ref]).fetchOne(db)
            if try editedLocally("food", existing?.id) { continue }
            var food = existing ?? Food(ref: ref, name: f.name, search: "", group: "Mes aliments", kcal: 0, protein: 0, carbs: 0, fat: 0, isFavorite: true)
            food.name = f.name
            food.search = Foods.searchable(f.name)
            food.kcal = f.kcal ?? 0
            food.protein = f.protein ?? 0
            food.carbs = f.carbs ?? 0
            food.fat = f.fat ?? 0
            try food.save(db)
            try stamp("food", food.id, f.updatedAt)
        }

        for d in batch.deleted ?? [] {
            if d.kind == "my_food" {
                try db.execute(sql: "DELETE FROM food WHERE ref = ? COLLATE NOCASE", arguments: ["mine:\(d.uuid)"])
                continue
            }
            guard let uuid = UUID(uuidString: d.uuid) else { continue }
            switch d.kind {
            case "exercise":
                // Un exercice déjà fait sur le téléphone est archivé : l'historique le garde.
                guard let exercise = try Exercise.filter(Column("uuid") == uuid).fetchOne(db) else { continue }
                if try WorkoutEntry.filter(sql: "exerciseId = ?", arguments: [exercise.id]).fetchCount(db) > 0 {
                    try db.execute(sql: "UPDATE exercise SET isArchived = 1 WHERE id = ?", arguments: [exercise.id])
                } else {
                    _ = try exercise.delete(db)
                }
            case "routine": _ = try Routine.filter(Column("uuid") == uuid).deleteAll(db)
            case "workout": _ = try Workout.filter(Column("uuid") == uuid).filter(sql: "endedAt IS NOT NULL").deleteAll(db)
            case "body_metric": _ = try BodyMetric.filter(Column("uuid") == uuid).deleteAll(db)
            case "food_entry": _ = try FoodEntry.filter(Column("uuid") == uuid).deleteAll(db)
            default: break
            }
        }

        try db.execute(sql: "UPDATE syncState SET applying = 0")
    }
}

// MARK: - Jeton du compte, dans le trousseau

enum Keychain {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "fr.fonte.app.sync",
        kSecAttrAccount as String: "token",
    ]

    static var token: String? {
        get {
            var item: CFTypeRef?
            var search = query
            search[kSecReturnData as String] = true
            guard SecItemCopyMatching(search as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        }
        set {
            SecItemDelete(query as CFDictionary)
            guard let newValue else { return }
            var item = query
            item[kSecValueData as String] = Data(newValue.utf8)
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(item as CFDictionary, nil)
        }
    }
}
