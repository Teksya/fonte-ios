import SwiftUI
import FonteKit

// « Préparer mes repas » du site : l'IA compose les repas d'un ou plusieurs jours selon tes besoins, tes goûts et
// ton budget. Les chiffres viennent de la table Ciqual. On ajoute un repas au journal en un geste.

struct MealPlanState: Decodable {
    struct Values: Decodable, Hashable {
        var kcal: Double?
        var protein: Double?
        var carbs: Double?
        var fat: Double?
    }
    struct PlannedMeal: Decodable, Identifiable, Hashable {
        var index: Int
        var meal: String
        var mealLabel: String?
        var title: String
        var minutes: Int?
        var leftover: Bool?
        var logged: Bool?
        var steps: [String]?
        var total: Values?
        var items: [MealEstimate.Item]
        var id: Int { index }

        static func == (a: PlannedMeal, b: PlannedMeal) -> Bool { a.index == b.index && a.title == b.title && a.logged == b.logged }
        func hash(into hasher: inout Hasher) { hasher.combine(index); hasher.combine(title) }
    }
    struct PlanDay: Decodable, Identifiable, Hashable {
        var index: Int
        var date: String
        var title: String
        var training: Bool?
        var total: Values?
        var meals: [PlannedMeal]
        var id: Int { index }
    }
    struct Shopping: Decodable, Hashable {
        var label: String
        var grams: Double?
    }
    struct Plan: Decodable {
        var createdAt: String?
        var summary: String?
        var tips: [String]?
        var days: [PlanDay]
        var shopping: [Shopping]?
    }
    struct Choice: Decodable, Hashable {
        var value: String
        var label: String
    }
    struct Choices: Decodable {
        var days: [Int]?
        var meals: [Choice]?
        var diet: [Choice]?
        var budget: [Choice]?
        var cookMinutes: [Int]?

        enum CodingKeys: String, CodingKey { case days, meals, diet, budget, cookMinutes = "cook_minutes" }
    }
    struct Defaults: Decodable {
        var days: Int?
        var meals: [String]?
        var eaten: Bool?
        var batch: Bool?
        var note: String?
        var diet: String?
        var allergies: String?
        var dislikes: String?
        var budget: String?
        var cookMinutes: Int?

        enum CodingKeys: String, CodingKey { case days, meals, eaten, batch, note, diet, allergies, dislikes, budget, cookMinutes = "cook_minutes" }
    }

    var status: String
    var error: String?
    var plan: Plan?
    var defaults: Defaults?
    var choices: Choices?
}

struct MealPlanView: View {
    @State private var state: MealPlanState?
    @State private var error: String?
    @State private var asking = false
    @State private var working = false
    @State private var confirmClear = false

    var body: some View {
        List {
            if let error {
                Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.footnote) }
            }
            if let state {
                if state.status == "running" {
                    Section {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Tes repas sont en préparation. Ça prend une à deux minutes.")
                        }
                    }
                }
                if state.status == "failed", let message = state.error {
                    Section { Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                }
                if let plan = state.plan {
                    if let summary = plan.summary, !summary.isEmpty {
                        Section { Text(summary) }
                    }
                    ForEach(plan.days) { day in
                        Section {
                            ForEach(day.meals) { meal in
                                NavigationLink { PlannedMealView(day: day, meal: meal) { await reload() } } label: {
                                    PlannedMealRow(meal: meal)
                                }
                            }
                        } header: {
                            HStack {
                                Text(day.title)
                                Spacer()
                                if let kcal = day.total?.kcal { Text("\(Int(kcal)) kcal").monospacedDigit() }
                            }
                        }
                    }
                    if let shopping = plan.shopping, !shopping.isEmpty {
                        Section("Liste de courses") {
                            ForEach(shopping, id: \.self) { item in
                                LabeledContent(item.label, value: item.grams.map { "\(Format.number($0, maxDecimals: 0)) g" } ?? "")
                            }
                        }
                    }
                    if let tips = plan.tips, !tips.isEmpty {
                        Section("Conseils") { ForEach(tips, id: \.self) { Text($0) } }
                    }
                } else if state.status == "none" {
                    ContentUnavailableView {
                        Label("Pas encore de plan", systemImage: "fork.knife.circle")
                    } description: {
                        Text("Le coach compose tes repas d'un à sept jours, selon tes besoins, tes goûts, ton budget et ton temps.")
                    } actions: {
                        Button("Préparer mes repas") { asking = true }.glassButton(prominent: true).tint(.fonteFill)
                    }
                }
            } else if error == nil {
                ProgressView()
            }
        }
        .navigationTitle("Mes repas")
        .toolbar {
            Menu {
                Button { asking = true } label: { Label("Préparer de nouveaux repas", systemImage: "wand.and.stars") }
                if state?.plan != nil {
                    Button(role: .destructive) { confirmClear = true } label: { Label("Effacer le plan", systemImage: "trash") }
                }
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel("Préparer ou effacer")
            .disabled(state == nil || state?.status == "running" || working)
        }
        .confirmationDialog("Effacer le plan ?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Effacer le plan", role: .destructive) { Task { await clear() } }
        } message: {
            Text("Les repas déjà ajoutés à ton journal restent.")
        }
        .sheet(isPresented: $asking) {
            if let state { MealPlanForm(state: state) { await reload() } }
        }
        .task { await reload() }
        .task(id: state?.status) {
            // Pendant la préparation : on regarde toutes les 10 s.
            while state?.status == "running", !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                await reload()
            }
        }
        .refreshable { await reload() }
    }

    private func reload() async {
        do { state = try await FonteAPI.get("meal-plan"); error = nil } catch { self.error = error.localizedDescription }
    }

    private func clear() async {
        working = true
        defer { working = false }
        do { state = try await FonteAPI.send("DELETE", "meal-plan") } catch { self.error = error.localizedDescription }
    }
}

private struct PlannedMealRow: View {
    let meal: MealPlanState.PlannedMeal
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(meal.mealLabel ?? meal.meal).font(.caption.weight(.semibold)).foregroundStyle(.fonte)
                if meal.logged == true { Label("Ajouté", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green) }
                if meal.leftover == true { Text("Reste de la veille").font(.caption).foregroundStyle(.secondary) }
            }
            Text(meal.title).font(.headline)
            HStack(spacing: 10) {
                if let kcal = meal.total?.kcal { Text("\(Int(kcal)) kcal") }
                if let protein = meal.total?.protein { Text("P \(Format.number(protein, maxDecimals: 0)) g") }
                if let minutes = meal.minutes, minutes > 0 { Label("\(minutes) min", systemImage: "clock") }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Un repas du plan : les aliments, la recette, et « Ajouter au journal ».
private struct PlannedMealView: View {
    let day: MealPlanState.PlanDay
    let meal: MealPlanState.PlannedMeal
    var changed: () async -> Void
    @State private var logged = false
    @State private var error: String?

    var body: some View {
        List {
            Section("Aliments") {
                ForEach(meal.items) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.logLabel ?? item.label)
                        Text("\(Int(item.kcal)) kcal · P \(Format.number(item.protein, maxDecimals: 0)) g · G \(Format.number(item.carbs, maxDecimals: 0)) g · L \(Format.number(item.fat, maxDecimals: 0)) g")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if let steps = meal.steps, !steps.isEmpty {
                Section("Préparation") {
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(index + 1).").foregroundStyle(.fonte).monospacedDigit()
                            Text(step)
                        }
                    }
                }
            }
            Section {
                Button {
                    Task { await log() }
                } label: {
                    Label(logged || meal.logged == true ? "Déjà ajouté au journal" : "Ajouter au journal", systemImage: "fork.knife")
                }
                .disabled(logged || meal.logged == true)
                if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            } footer: {
                Text("Ajouté au \(Day.date(day.date)?.formatted(.dateTime.weekday(.wide).day().month()) ?? day.date), \((meal.mealLabel ?? meal.meal).lowercased()).")
            }
        }
        .navigationTitle(meal.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func log() async {
        let journalMeal = Meal(rawValue: meal.meal) ?? Meal.at(.now)
        let service = NutritionService()
        for item in meal.items { attempt { try service.log(item, meal: journalMeal, day: day.date) } }
        logged = true
        struct Body: Encodable { let day: Int; let meal: Int }
        do {
            let _: MealPlanState = try await FonteAPI.send("POST", "meal-plan/logged", body: Body(day: day.index, meal: meal.index))
            await changed()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Le formulaire « Préparer mes repas ».
private struct MealPlanForm: View {
    @Environment(\.dismiss) private var dismiss
    let state: MealPlanState
    var started: () async -> Void

    @State private var start = Date.now
    @State private var days = 1
    @State private var meals: Set<String> = []
    @State private var eaten = true
    @State private var batch = false
    @State private var note = ""
    @State private var diet = "omnivore"
    @State private var allergies = ""
    @State private var dislikes = ""
    @State private var budget = "moyen"
    @State private var cookMinutes = 30
    @State private var sending = false
    @State private var error: String?
    @State private var filled = false

    var body: some View {
        let choices = state.choices
        NavigationStack {
            Form {
                Section {
                    DatePicker("À partir du", selection: $start, in: Date.now..., displayedComponents: .date)
                    Picker("Durée", selection: $days) {
                        ForEach(choices?.days ?? [1, 2, 3, 5, 7], id: \.self) { Text("\($0) jour\($0 > 1 ? "s" : "")").tag($0) }
                    }
                    ForEach(choices?.meals ?? [], id: \.self) { choice in
                        Toggle(choice.label, isOn: Binding(get: { meals.contains(choice.value) },
                                                           set: { if $0 { meals.insert(choice.value) } else { meals.remove(choice.value) } }))
                    }
                } header: {
                    Text("Quoi")
                } footer: {
                    Text("Aucun repas coché : tous les repas.")
                }
                Section {
                    Toggle("Tenir compte de ce que j'ai déjà mangé aujourd'hui", isOn: $eaten)
                    Toggle("Cuisiner moins souvent (restes)", isOn: $batch)
                    TextField("Précision (ex. je mange au self le midi)", text: $note, axis: .vertical)
                }
                Section("Mes préférences") {
                    Picker("Alimentation", selection: $diet) {
                        ForEach(choices?.diet ?? [], id: \.self) { Text($0.label).tag($0.value) }
                    }
                    TextField("Allergies", text: $allergies)
                    TextField("Ce que je n'aime pas", text: $dislikes)
                    Picker("Budget", selection: $budget) {
                        ForEach(choices?.budget ?? [], id: \.self) { Text($0.label).tag($0.value) }
                    }
                    Picker("Temps de cuisine", selection: $cookMinutes) {
                        ForEach(choices?.cookMinutes ?? [10, 20, 30, 45, 60], id: \.self) { Text("\($0) min").tag($0) }
                    }
                }
                if let error { Section { Text(error).foregroundStyle(.red).font(.footnote) } }
            }
            .navigationTitle("Préparer mes repas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Préparer") { Task { await send() } }.disabled(sending)
                }
            }
            .onAppear(perform: fill)
        }
    }

    private func fill() {
        guard !filled, let d = state.defaults else { return }
        filled = true
        days = d.days ?? 1
        meals = Set(d.meals ?? [])
        eaten = d.eaten ?? true
        batch = d.batch ?? false
        note = d.note ?? ""
        diet = d.diet ?? "omnivore"
        allergies = d.allergies ?? ""
        dislikes = d.dislikes ?? ""
        budget = d.budget ?? "moyen"
        cookMinutes = d.cookMinutes ?? 30
    }

    private func send() async {
        sending = true
        error = nil
        defer { sending = false }
        // Le site vise ce qui reste d'après son journal : on lui envoie d'abord le nôtre.
        await SyncService.shared.syncIfConnected()
        struct Body: Encodable {
            let start: String, days: Int, meals: [String], eaten: Bool, batch: Bool, note: String?
            let diet: String, allergies: String, dislikes: String, budget: String, cook_minutes: Int
        }
        let body = Body(start: Day.key(start), days: days, meals: Array(meals), eaten: eaten, batch: batch,
                        note: note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note,
                        diet: diet, allergies: allergies, dislikes: dislikes, budget: budget, cook_minutes: cookMinutes)
        do {
            let _: MealPlanState = try await FonteAPI.send("POST", "meal-plan", body: body)
            dismiss()
            await started()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
