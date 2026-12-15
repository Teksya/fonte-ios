import SwiftUI
import GRDB
import FonteKit

/// « Copier un jour » du site : les repas d'un autre jour (la veille par défaut), tous ou seulement certains,
/// recopiés dans le jour affiché avec les mêmes valeurs.
struct CopyDayView: View {
    @Environment(\.dismiss) private var dismiss
    /// Le jour qui reçoit les lignes (« 2026-12-15 »).
    let target: String
    @State private var from: Date
    @State private var meals: Set<Meal>
    @State private var source: LiveQuery<[FoodEntry]>

    init(target: String, meals: Set<Meal> = []) {
        self.target = target
        let base = Day.date(target) ?? .now
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: base) ?? base
        _from = State(initialValue: yesterday)
        _meals = State(initialValue: meals)
        _source = State(initialValue: Self.query(for: Day.key(yesterday)))
    }

    private static func query(for key: String) -> LiveQuery<[FoodEntry]> {
        LiveQuery([]) { db in try FoodEntry.filter(sql: "day = ?", arguments: [key]).order(sql: "createdAt, id").fetchAll(db) }
    }

    /// Les lignes qui partiraient : sans repas coché, toute la journée.
    private var selected: [FoodEntry] {
        source.value.filter { entry in meals.isEmpty || (entry.meal.map { meals.contains($0) } ?? false) }
    }

    private var sameDay: Bool { Day.key(from) == target }

    var body: some View {
        let lines = selected
        NavigationStack {
            Form {
                Section {
                    DatePicker("Jour à copier", selection: $from, in: ...Date.now, displayedComponents: .date)
                }
                Section {
                    ForEach(Meal.allCases) { meal in
                        Button {
                            if meals.contains(meal) { meals.remove(meal) } else { meals.insert(meal) }
                        } label: {
                            HStack {
                                Label(meal.label, systemImage: meal.symbol)
                                Spacer()
                                if meals.contains(meal) { Image(systemName: "checkmark").foregroundStyle(.fonte) }
                            }
                        }
                        .tint(.primary)
                    }
                } header: {
                    Text("Repas")
                } footer: {
                    Text("Rien de coché : toute la journée.")
                }
                Section {
                    if sameDay {
                        Text("Choisis un autre jour que celui affiché.").foregroundStyle(.secondary)
                    } else if lines.isEmpty {
                        Text("Rien à copier ce jour-là.").foregroundStyle(.secondary)
                    } else {
                        ForEach(lines) { entry in
                            HStack {
                                Text(entry.label).lineLimit(2)
                                Spacer()
                                if let kcal = entry.kcal { Text("\(Int(kcal)) kcal").monospacedDigit().foregroundStyle(.secondary) }
                            }
                            .font(.subheadline)
                        }
                    }
                } header: {
                    if !sameDay && !lines.isEmpty {
                        Text("\(lines.count) ligne\(lines.count > 1 ? "s" : "") · \(Int(lines.reduce(0) { $0 + ($1.kcal ?? 0) })) kcal")
                    }
                }
            }
            .navigationTitle("Copier un jour")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: from) { _, date in source = Self.query(for: Day.key(date)) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Copier") {
                        attempt { try NutritionService().copyDay(from: Day.key(from), to: target, meals: meals) }
                        dismiss()
                    }
                    .disabled(sameDay || lines.isEmpty)
                }
            }
        }
    }
}
