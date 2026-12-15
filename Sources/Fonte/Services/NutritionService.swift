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

    /// Recopie un repas d'un autre jour (le petit-déj d'hier, souvent le même).
    func copyMeal(_ meal: Meal, from source: String, to day: String) throws {
        try copyDay(from: source, to: day, meals: [meal])
    }

    /// « Copier un jour » du site (copyDay de src/foods.ts) : les lignes d'un autre jour, mêmes valeurs.
    /// Sans repas choisi : toute la journée, lignes sans repas comprises. Renvoie le nombre de lignes copiées.
    @discardableResult
    func copyDay(from source: String, to day: String, meals: Set<Meal> = []) throws -> Int {
        try database.writer.write { db in
            let entries = try FoodEntry.filter(sql: "day = ?", arguments: [source]).order(sql: "createdAt, id").fetchAll(db)
                .filter { entry in meals.isEmpty || (entry.meal.map { meals.contains($0) } ?? false) }
            let now = Date.now
            for (index, entry) in entries.enumerated() {
                var copy = entry
                copy.id = nil
                copy.uuid = UUID()
                copy.day = day
                // Une milliseconde d'écart : les lignes gardent leur ordre dans le journal.
                copy.createdAt = now.addingTimeInterval(Double(index) / 1000)
                try copy.insert(db)
            }
            return entries.count
        }
    }

    /// Corrige une ligne du journal (le « Modifier » du site) : repas, nom, valeurs.
    /// Même ligne, même uuid : la synchro envoie une mise à jour, pas une nouvelle ligne.
    func update(_ entry: FoodEntry, meal: Meal?, label: String, kcal: Double?, protein: Double?, carbs: Double?, fat: Double?) throws {
        var updated = entry
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.meal = meal
        updated.label = String((name.isEmpty ? entry.label : name).prefix(120))
        // Vide ou négatif : inconnu, comme sur le site.
        func value(_ x: Double?) -> Double? { x.flatMap { $0 >= 0 ? $0 : nil } }
        updated.kcal = value(kcal)
        updated.protein = value(protein)
        updated.carbs = value(carbs)
        updated.fat = value(fat)
        try database.writer.write { db in try updated.update(db) }
    }

    /// L'ajout rapide de protéines du site (addProtein de src/protein.ts) : 1 à 300 g, un nom facultatif (« Shaker »).
    func logProtein(grams: Int, label: String?, meal: Meal?, day: String) throws {
        guard (1...300).contains(grams) else { return }
        let name = (label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        try logManual(label: name.isEmpty ? "Protéines" : String(name.prefix(80)), macros: Macros(protein: Double(grams)), meal: meal, day: day)
    }

    /// Retire la dernière ligne ajoutée au journal du jour, pour corriger une erreur (undoProtein du site).
    /// Faux s'il n'y avait rien à retirer.
    @discardableResult
    func undoLastEntry(day: String) throws -> Bool {
        try database.writer.write { db in
            guard let last = try FoodEntry.filter(sql: "day = ?", arguments: [day]).order(sql: "createdAt DESC, id DESC").fetchOne(db) else {
                return false
            }
            return try last.delete(db)
        }
    }

    /// Un aliment à soi (étiquette d'un produit, plat maison), valeurs pour 100 g.
    /// Avec `replacing`, corrige un aliment déjà enregistré (même ref : le journal et la synchro le retrouvent).
    func saveCustomFood(name: String, per100: Macros, portion: Foods.Portion? = nil, replacing existing: Food? = nil) throws {
        var food = existing ?? Food(ref: "mine:\(UUID().uuidString)", name: name, search: "", group: "Mes aliments",
                                    kcal: 0, protein: 0, carbs: 0, fat: 0, isFavorite: true)
        food.name = name
        food.search = Foods.searchable(name)
        food.kcal = per100.kcal; food.protein = per100.protein; food.carbs = per100.carbs; food.fat = per100.fat
        food.portionLabel = portion?.label
        food.portionGrams = portion?.grams
        try database.writer.write { db in try food.save(db) }
    }

    /// Une ligne proposée par l'IA (estimation ou plan de repas) : la ligne du site, ses valeurs, sa référence d'aliment.
    func log(_ item: MealEstimate.Item, meal: Meal, day: String) throws {
        let label = item.logLabel ?? item.grams.map { "\(item.label), \(Format.number($0, maxDecimals: 0)) g" } ?? item.label
        var entry = FoodEntry(day: day, meal: meal, label: String(label.prefix(120)),
                              kcal: item.kcal, protein: item.protein, carbs: item.carbs, fat: item.fat,
                              foodRef: item.foodRef, grams: item.grams)
        try database.writer.write { db in try entry.insert(db) }
    }

    // MARK: Recettes

    /// Ajoute des portions d'une recette au journal.
    func log(_ detail: RecipeDetail, servings: Double, meal: Meal, day: String) throws {
        let share = servings / max(detail.recipe.servings, 0.5)
        let t = detail.totals
        var entry = FoodEntry(day: day, meal: meal,
                              label: String("\(detail.recipe.name), \(Format.number(servings)) portion\(servings > 1 ? "s" : "")".prefix(120)),
                              kcal: t.kcal * share, protein: t.protein * share, carbs: t.carbs * share, fat: t.fat * share,
                              foodRef: "recipe:\(detail.recipe.uuid.uuidString.lowercased())", grams: detail.totalGrams * share)
        try database.writer.write { db in try entry.insert(db) }
    }

    /// Enregistre une recette et remplace ses ingrédients. Renvoie la recette (avec son id).
    @discardableResult
    func save(_ recipe: Recipe, items: [RecipeItem]) throws -> Recipe {
        try database.writer.write { db in
            var saved = recipe
            try saved.save(db)
            try db.execute(sql: "DELETE FROM recipeItem WHERE recipeId = ?", arguments: [saved.id])
            for (index, item) in items.enumerated() {
                var copy = item
                copy.id = nil
                copy.recipeId = saved.id!
                copy.sort = index
                try copy.insert(db)
            }
            return saved
        }
    }

    func delete(_ recipe: Recipe) throws {
        _ = try database.writer.write { db in try recipe.delete(db) }
    }

    /// Les totaux des derniers jours, et les pesées, pour la vue semaine et la dépense réelle.
    func history(days: Int) throws -> (intakes: [DailyIntake], totals: [String: Macros], weighIns: [WeighIn]) {
        try database.writer.read { db in
            let since = Day.key(Date.now.addingTimeInterval(-Double(days) * 86_400))
            let rows = try Row.fetchAll(db, sql: """
                SELECT day, SUM(COALESCE(kcal, 0)) AS kcal, SUM(COALESCE(protein, 0)) AS protein,
                       SUM(COALESCE(carbs, 0)) AS carbs, SUM(COALESCE(fat, 0)) AS fat
                FROM foodEntry WHERE day >= ? GROUP BY day
                """, arguments: [since])
            var totals: [String: Macros] = [:]
            var intakes: [DailyIntake] = []
            for row in rows {
                let key: String = row["day"]
                let macros = Macros(kcal: row["kcal"], protein: row["protein"], carbs: row["carbs"], fat: row["fat"])
                totals[key] = macros
                if let date = Day.date(key) { intakes.append(DailyIntake(day: date, kcal: macros.kcal)) }
            }
            let weighIns = try BodyMetric.filter(sql: "weightKg IS NOT NULL AND date >= ?", arguments: [Date.now.addingTimeInterval(-Double(days + 14) * 86_400)])
                .fetchAll(db).map { WeighIn(date: $0.date, kg: $0.weightKg!) }
            return (intakes, totals, weighIns)
        }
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
