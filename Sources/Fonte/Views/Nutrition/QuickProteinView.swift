import SwiftUI
import FonteKit

/// L'ajout rapide de protéines du site (tableau de bord) : une quantité, un nom facultatif (« Shaker », « Skyr »),
/// ce qui est déjà noté dans la journée, et « Annuler le dernier ajout ».
struct QuickProteinView: View {
    @Environment(\.dismiss) private var dismiss
    /// La journée affichée, à jour (relue par le journal).
    let day: NutritionDay
    let goal: Double
    @State private var grams: Int?
    @State private var label = ""
    @State private var meal: Meal = Meal.at(.now)

    private var proteinEntries: [FoodEntry] { day.entries.filter { ($0.protein ?? 0) > 0 } }
    private var total: Double { day.entries.reduce(0) { $0 + ($1.protein ?? 0) } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Aujourd'hui") {
                        Text("\(Format.number(total, maxDecimals: 0)) / \(Format.number(goal, maxDecimals: 0)) g").monospacedDigit()
                    }
                    if !proteinEntries.isEmpty {
                        Text(proteinEntries.map { "\(Format.number($0.protein ?? 0, maxDecimals: 0)) g (\($0.label))" }.joined(separator: " + "))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Repère : 1,6 à 2,2 g par kg de poids de corps. L'objectif se règle dans ton profil.")
                }
                Section("Ajout rapide") {
                    HStack(spacing: 8) {
                        ForEach([10, 20, 25, 30, 40], id: \.self) { value in
                            Button { grams = value } label: {
                                Text("\(value) g").monospacedDigit().lineLimit(1).frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .tint(grams == value ? Color.pink : Color.secondary)
                        }
                    }
                    LabeledContent("Protéines") {
                        HStack {
                            TextField("20", value: $grams, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                            Text("g").foregroundStyle(.secondary)
                        }
                    }
                    TextField("Quoi ? Shaker, poulet, skyr… (facultatif)", text: $label)
                    Picker("Repas", selection: $meal) { ForEach(Meal.allCases) { Text($0.label).tag($0) } }
                }
                if let last = day.entries.last {
                    Section {
                        Button("Annuler le dernier ajout", role: .destructive) {
                            attempt { try NutritionService().undoLastEntry(day: day.day) }
                        }
                    } footer: {
                        Text("Retire « \(last.label) » du journal.")
                    }
                }
            }
            .navigationTitle("Protéines")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") {
                        if let grams { attempt { try NutritionService().logProtein(grams: grams, label: label, meal: meal, day: day.day) } }
                        dismiss()
                    }
                    .disabled(!(1...300).contains(grams ?? 0))
                }
            }
        }
    }
}
