import SwiftUI
import FonteKit

/// Corriger une ligne du journal, comme le « Modifier » du site : repas, nom, calories et macros.
/// La ligne garde son uuid : la synchro l'envoie comme une mise à jour.
struct FoodEntryEditor: View {
    @Environment(\.dismiss) private var dismiss
    let entry: FoodEntry
    @State private var label: String
    @State private var meal: Meal?
    @State private var kcal: Double?
    @State private var protein: Double?
    @State private var carbs: Double?
    @State private var fat: Double?

    init(entry: FoodEntry) {
        self.entry = entry
        _label = State(initialValue: entry.label)
        _meal = State(initialValue: entry.meal)
        _kcal = State(initialValue: entry.kcal)
        _protein = State(initialValue: entry.protein)
        _carbs = State(initialValue: entry.carbs)
        _fat = State(initialValue: entry.fat)
    }

    /// Mêmes bornes que les champs du site (foodFields de NutritionWidgets.ts).
    private var valid: Bool {
        func within(_ x: Double?, _ limit: Double) -> Bool { x.map { (0...limit).contains($0) } ?? true }
        return !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && within(kcal, 5000) && within(protein, 400) && within(carbs, 800) && within(fat, 400)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Aliment ou plat", text: $label)
                Picker("Repas", selection: $meal) {
                    Text("Sans repas").tag(Meal?.none)
                    ForEach(Meal.allCases) { Text($0.label).tag(Optional($0)) }
                }
                Section {
                    MacroField(name: "Calories", value: $kcal, unit: "kcal")
                    MacroField(name: "Protéines", value: $protein, unit: "g")
                    MacroField(name: "Glucides", value: $carbs, unit: "g")
                    MacroField(name: "Lipides", value: $fat, unit: "g")
                } footer: {
                    Text("Laisse vide ce que tu ne connais pas.")
                }
                Section {
                    Button("Retirer du journal", role: .destructive) {
                        attempt { try NutritionService().delete(entry) }
                        dismiss()
                    }
                }
            }
            .navigationTitle("Modifier")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        attempt { try NutritionService().update(entry, meal: meal, label: label, kcal: kcal, protein: protein, carbs: carbs, fat: fat) }
                        dismiss()
                    }
                    .disabled(!valid)
                }
            }
        }
    }
}

/// Une valeur du journal : nom à gauche, chiffre et unité à droite.
struct MacroField: View {
    let name: String
    @Binding var value: Double?
    let unit: String

    var body: some View {
        LabeledContent(name) {
            HStack {
                TextField("—", value: $value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                Text(unit).foregroundStyle(.secondary)
            }
        }
    }
}
