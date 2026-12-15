import SwiftUI
import FonteKit

/// « Estimer un repas » du site : tu décris ce que tu as mangé, l'IA choisit les aliments de la table et leur poids,
/// le calcul fait les chiffres. Tu corriges, puis tout part au journal.
struct EstimateMealView: View {
    @Environment(\.dismiss) private var dismiss
    @State var meal: Meal
    let day: String

    @State private var text = ""
    @State private var estimate: MealEstimate?
    @State private var removed: Set<String> = []
    @State private var working = false
    @State private var error: String?

    private var kept: [MealEstimate.Item] { estimate?.items.filter { !removed.contains($0.id) } ?? [] }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Ex. une assiette de pâtes bolognaise, un yaourt et une pomme", text: $text, axis: .vertical)
                        .lineLimit(3...8)
                    Picker("Repas", selection: $meal) { ForEach(Meal.allCases) { Text($0.label).tag($0) } }
                    Button {
                        Task { await run() }
                    } label: {
                        HStack {
                            Label("Estimer", systemImage: "wand.and.stars")
                            Spacer()
                            if working { ProgressView() }
                        }
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).count < 3 || working)
                } footer: {
                    Text("Donne les quantités si tu les connais (une assiette, 2 œufs, 150 g). Les valeurs viennent de la table Ciqual.")
                }
                if let error {
                    Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.footnote) }
                }
                if let estimate {
                    Section {
                        ForEach(kept) { item in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.grams.map { "\(item.label), \(Format.number($0, maxDecimals: 0)) g" } ?? item.label)
                                Text("\(Int(item.kcal)) kcal · P \(Format.number(item.protein, maxDecimals: 0)) g · G \(Format.number(item.carbs, maxDecimals: 0)) g · L \(Format.number(item.fat, maxDecimals: 0)) g")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .onDelete { offsets in for index in offsets { removed.insert(kept[index].id) } }
                    } header: {
                        Text("Ce que l'IA a trouvé")
                    } footer: {
                        if let note = estimate.note, !note.isEmpty { Text(note) } else { Text("Glisse une ligne pour la retirer.") }
                    }
                    let total = kept.reduce(Macros()) { $0 + Macros(kcal: $1.kcal, protein: $1.protein, carbs: $1.carbs, fat: $1.fat) }
                    Section("Total") {
                        LabeledContent("Calories", value: "\(Int(total.kcal)) kcal")
                        LabeledContent("Protéines", value: "\(Format.number(total.protein)) g")
                        LabeledContent("Glucides", value: "\(Format.number(total.carbs)) g")
                        LabeledContent("Lipides", value: "\(Format.number(total.fat)) g")
                    }
                }
            }
            .navigationTitle("Estimer un repas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") {
                        let service = NutritionService()
                        for item in kept {
                            let label = item.grams.map { "\(item.label), \(Format.number($0, maxDecimals: 0)) g" } ?? item.label
                            attempt {
                                try service.logManual(label: label, macros: Macros(kcal: item.kcal, protein: item.protein, carbs: item.carbs, fat: item.fat),
                                                      meal: meal, day: day)
                            }
                        }
                        dismiss()
                    }
                    .disabled(kept.isEmpty)
                }
            }
        }
    }

    private func run() async {
        working = true
        error = nil
        defer { working = false }
        struct Body: Encodable { let text: String }
        do {
            estimate = try await FonteAPI.send("POST", "nutrition/estimate", body: Body(text: text))
            removed = []
            if estimate?.items.isEmpty == true { error = "L'IA n'a rien reconnu. Précise les aliments et les quantités." }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
