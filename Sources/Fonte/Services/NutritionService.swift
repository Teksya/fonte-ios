// La nutrition : profil, journal du jour, eau, et les aliments scannés (Open Food Facts).
import Foundation
import GRDB
import FonteKit

/// Le profil (sexe, âge, taille, objectif, activité) : gardé sur le téléphone, il sert aux besoins du jour.
enum ProfileStore {
    private static let key = "bodyProfile"

    static func load() -> BodyProfile {
        guard let data = UserDefaults.standard.data(forKey: key), let profile = try? JSONDecoder().decode(BodyProfile.self, from: data) else {
            return BodyProfile()
        }
        return profile
    }

    static func save(_ profile: BodyProfile) {
        if let data = try? JSONEncoder().encode(profile) { UserDefaults.standard.set(data, forKey: key) }
    }
}

/// Une journée de nutrition, prête pour l'écran.
struct NutritionDay: Equatable {
    var day: String
    var entries: [FoodEntry]
    var waterMl: Int
    var weight: Double?

    var totals: Macros { entries.reduce(Macros()) { $0 + $1.macros } }
    func entries(for meal: Meal) -> [FoodEntry] { entries.filter { $0.meal == meal } }
    var unsorted: [FoodEntry] { entries.filter { $0.meal == nil } }

    static func load(_ day: String, _ db: Database) throws -> NutritionDay {
        NutritionDay(
            day: day,
            entries: try FoodEntry.filter(sql: "day = ?", arguments: [day]).order(sql: "createdAt").fetchAll(db),
            waterMl: try Int.fetchOne(db, sql: "SELECT COALESCE(SUM(ml), 0) FROM waterEntry WHERE day = ?", arguments: [day]) ?? 0,
            weight: try Queries.latestWeight(db)
        )
    }
}

struct NutritionService {
    var database: AppDatabase = .shared

    /// Ajoute une quantité d'un aliment au journal.
    func log(_ food: Food, grams: Double, portion: Foods.Portion?, count: Double, meal: Meal, day: String) throws {
        let macros = Foods.amount(per100: food.per100, grams: grams)
        var entry = FoodEntry(day: day, meal: meal, label: Foods.label(name: food.name, grams: grams, portion: portion, count: count),
                              kcal: macros.kcal, protein: macros.protein, carbs: macros.carbs, fat: macros.fat, foodRef: food.ref, grams: grams)
        try database.writer.write { db in try entry.insert(db) }
    }

    /// Une saisie libre : un nom et ce qu'on connaît (calories, ou juste des protéines).
    func logManual(label: String, macros: Macros, meal: Meal?, day: String) throws {
        var entry = FoodEntry(day: day, meal: meal, label: String(label.prefix(120)),
                              kcal: macros.kcal > 0 ? macros.kcal : nil, protein: macros.protein > 0 ? macros.protein : nil,
                              carbs: macros.carbs > 0 ? macros.carbs : nil, fat: macros.fat > 0 ? macros.fat : nil)
        try database.writer.write { db in try entry.insert(db) }
    }

    /// Refaire une ligne déjà notée (aujourd'hui, ou un autre jour).
    func repeatEntry(_ entry: FoodEntry, meal: Meal, day: String) throws {
        var copy = entry
        copy.id = nil
        copy.uuid = UUID()
        copy.day = day
        copy.meal = meal
        copy.createdAt = .now
        try database.writer.write { db in try copy.insert(db) }
    }

    func delete(_ entry: FoodEntry) throws {
        _ = try database.writer.write { db in try entry.delete(db) }
    }

    func addWater(_ ml: Int, day: String) throws {
        var entry = WaterEntry(day: day, ml: ml)
        try database.writer.write { db in try entry.insert(db) }
    }

    func undoWater(day: String) throws {
        try database.writer.write { db in
            try db.execute(sql: "DELETE FROM waterEntry WHERE id = (SELECT MAX(id) FROM waterEntry WHERE day = ?)", arguments: [day])
        }
    }

    func toggleFavorite(_ food: Food) throws {
        var updated = food
        updated.isFavorite.toggle()
        try database.writer.write { db in try updated.update(db) }
    }

    /// Un produit scanné : d'abord dans la base du téléphone, sinon sur Open Food Facts (puis gardé).
    func product(barcode: String) async throws -> Food? {
        let ref = "off:\(barcode.filter(\.isNumber))"
        if let known = try await database.writer.read({ db in try Food.filter(sql: "ref = ?", arguments: [ref]).fetchOne(db) }) {
            return known
        }
        guard let url = OpenFoodFactsProduct.url(barcode: barcode) else { return nil }
        var request = URLRequest(url: url)
        request.setValue("Fonte iOS - app de musculation", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: request)
        let response = try JSONDecoder().decode(OpenFoodFactsProduct.Response.self, from: data)
        guard response.status == 1, let product = response.product, let per100 = product.per100 else { return nil }
        let draft = Food(ref: ref, name: product.displayName, search: Foods.searchable(product.displayName), group: "Produits scannés",
                         kcal: per100.kcal, protein: per100.protein, carbs: per100.carbs, fat: per100.fat)
        return try await database.writer.write { db -> Food in
            var food = draft
            try food.insert(db)
            return food
        }
    }
}
