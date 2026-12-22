import SwiftUI
import GRDB
import FonteKit

/// Mes recettes : des plats maison, avec leurs ingrédients pesés, à ajouter au journal par portions. Comme le site.
struct RecipesView: View {
    @State private var recipes = LiveQuery<[RecipeDetail]>([]) { db in try RecipeDetail.all(db) }

    var body: some View {
        List {
            ForEach(recipes.value) { detail in
                NavigationLink { RecipeEditor(detail: detail) } label: { RecipeRow(detail: detail) }
            }
            .onDelete { offsets in
                let shown = recipes.value
                for index in offsets { attempt { try NutritionService().delete(shown[index].recipe) } }
            }
        }
        .navigationTitle("Mes recettes")
        .overlay {
            if recipes.value.isEmpty {
                ContentUnavailableView("Pas encore de recette", systemImage: "frying.pan",
                                       description: Text("Pèse les ingrédients d'un plat une fois, puis ajoute-le au journal en portions."))
            }
        }
        .toolbar {
            NavigationLink { RecipeEditor(detail: nil) } label: { Label("Nouvelle recette", systemImage: "plus") }
        }
    }
}

private struct RecipeRow: View {
    let detail: RecipeDetail
    var body: some View {
        let serving = detail.perServing
        VStack(alignment: .leading, spacing: 2) {
            Text(detail.recipe.name).font(.headline)
            Text("\(detail.items.count) ingrédient\(detail.items.count > 1 ? "s" : "") · \(Format.number(detail.recipe.servings)) portion\(detail.recipe.servings > 1 ? "s" : "")")
                .font(.caption).foregroundStyle(.secondary)
            Text("Par portion : \(Int(serving.kcal)) kcal · P \(Format.number(serving.protein, maxDecimals: 0)) g · G \(Format.number(serving.carbs, maxDecimals: 0)) g · L \(Format.number(serving.fat, maxDecimals: 0)) g")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Créer ou modifier une recette : le nom, le nombre de portions, les ingrédients et leur poids.
struct RecipeEditor: View {
    @Environment(\.dismiss) private var dismiss
    let detail: RecipeDetail?

    @State private var name = ""
    @State private var servings: Double = 2
    @State private var notes = ""
    @State private var items: [RecipeItem] = []
    @State private var picking = false
    @State private var loaded = false
    @State private var logging = false

    private var draft: RecipeDetail {
        var recipe = detail?.recipe ?? Recipe(name: name)
        recipe.name = name
        recipe.servings = servings
        return RecipeDetail(recipe: recipe, items: items)
    }

    var body: some View {
        let totals = draft.totals
        let serving = draft.perServing
        Form {
            Section {
                TextField("Nom (ex. Chili maison)", text: $name)
                Stepper("\(Format.number(servings)) portion\(servings > 1 ? "s" : "")", value: $servings, in: 1...30, step: 1)
                TextField("Notes (facultatif)", text: $notes, axis: .vertical)
            }
            Section {
                ForEach($items) { $item in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).lineLimit(2)
                            Text("\(Int(item.macros.kcal)) kcal · P \(Format.number(item.macros.protein, maxDecimals: 0)) g").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        TextField("g", value: $item.grams, format: .number)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 70)
                        Text("g").foregroundStyle(.secondary)
                    }
                }
                .onDelete { items.remove(atOffsets: $0) }
                .onMove { items.move(fromOffsets: $0, toOffset: $1) }
                Button { picking = true } label: { Label("Ajouter un ingrédient", systemImage: "plus") }
            } header: {
                Text("Ingrédients")
            } footer: {
                Text("Pèse les ingrédients crus, pour toute la recette.")
            }
            if !items.isEmpty {
                Section("Par portion") {
                    LabeledContent("Calories", value: "\(Int(serving.kcal)) kcal")
                    LabeledContent("Protéines", value: "\(Format.number(serving.protein)) g")
                    LabeledContent("Glucides", value: "\(Format.number(serving.carbs)) g")
                    LabeledContent("Lipides", value: "\(Format.number(serving.fat)) g")
                    LabeledContent("Toute la recette", value: "\(Int(totals.kcal)) kcal · \(Format.number(draft.totalGrams, maxDecimals: 0)) g")
                }
                if detail != nil {
                    Section {
                        Button { logging = true } label: { Label("Ajouter au journal", systemImage: "fork.knife") }
                    }
                }
            }
        }
        .navigationTitle(detail == nil ? "Nouvelle recette" : "Recette")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Enregistrer") {
                    var recipe = draft.recipe
                    recipe.name = name.trimmingCharacters(in: .whitespaces)
                    let note = notes.trimmingCharacters(in: .whitespacesAndNewlines)
                    recipe.notes = note.isEmpty ? nil : note
                    attempt { try NutritionService().save(recipe, items: items) }
                    dismiss()
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || items.isEmpty)
            }
            ToolbarItem(placement: .topBarTrailing) { EditButton() }
        }
        .sheet(isPresented: $picking) {
            IngredientPicker { food in
                let grams = food.portions.first?.grams ?? 100
                // Id provisoire (négatif) pour la liste : remplacé à l'enregistrement.
                items.append(RecipeItem(id: -Int64.random(in: 1...Int64.max), recipeId: detail?.recipe.id ?? 0, sort: items.count, foodRef: food.ref, name: food.name, grams: grams,
                                        kcal: food.kcal, protein: food.protein, carbs: food.carbs, fat: food.fat))
            }
        }
        .sheet(isPresented: $logging) {
            RecipeLogView(detail: draft, meal: Meal.at(.now), day: Day.key()) {}.presentationDetents([.medium, .large])
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let detail {
                name = detail.recipe.name; servings = detail.recipe.servings; notes = detail.recipe.notes ?? ""; items = detail.items
            }
        }
    }
}

/// Choisir un ingrédient dans les aliments (Ciqual, mes aliments, produits scannés).
private struct IngredientPicker: View {
    @Environment(\.dismiss) private var dismiss
    var onPick: (Food) -> Void
    @State private var search = ""
    @State private var results: [Food] = []

    var body: some View {
        NavigationStack {
            List(results) { food in
                Button {
                    onPick(food)
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(food.name).lineLimit(2)
                        Text("\(Int(food.kcal)) kcal · P \(Format.number(food.protein, maxDecimals: 1)) g pour 100 g").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .tint(.primary)
            }
            .overlay {
                if results.isEmpty {
                    ContentUnavailableView(search.isEmpty ? "Cherche un aliment" : "Rien trouvé", systemImage: "magnifyingglass")
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Riz, poulet, huile d'olive…")
            .navigationTitle("Ingrédient")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .task(id: search) {
                let term = search
                results = (try? await AppDatabase.shared.writer.read { db in try Queries.searchFoods(term, db) }) ?? []
            }
        }
    }
}

/// Combien de portions de la recette ajouter au journal.
struct RecipeLogView: View {
    @Environment(\.dismiss) private var dismiss
    let detail: RecipeDetail
    @State var meal: Meal
    let day: String
    var done: () -> Void
    @State private var servings: Double = 1

    var body: some View {
        let share = servings / max(detail.recipe.servings, 0.5)
        let t = detail.totals
        NavigationStack {
            Form {
                Section {
                    Text(detail.recipe.name).font(.headline)
                    Picker("Repas", selection: $meal) { ForEach(Meal.allCases) { Text($0.label).tag($0) } }
                    Stepper("\(Format.number(servings)) portion\(servings > 1 ? "s" : "")", value: $servings, in: 0.5...20, step: 0.5)
                }
                Section("Ça fait") {
                    LabeledContent("Calories", value: "\(Int(t.kcal * share)) kcal")
                    LabeledContent("Protéines", value: "\(Format.number(t.protein * share)) g")
                    LabeledContent("Glucides", value: "\(Format.number(t.carbs * share)) g")
                    LabeledContent("Lipides", value: "\(Format.number(t.fat * share)) g")
                }
            }
            .navigationTitle("Ajouter au journal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") {
                        attempt {
                            try NutritionService().log(detail, servings: servings, meal: meal, day: day)
                            done()
                        }
                        dismiss()
                    }
                }
            }
        }
    }
}
