import SwiftUI
import GRDB
import FonteKit

/// La nutrition du jour : objectifs calculés depuis le profil et la dernière pesée, journal par repas, eau.
struct NutritionTab: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @State private var date = Date.now
    /// Le jour affiché est « aujourd'hui » : après minuit, l'écran passe au jour suivant.
    @State private var followsToday = true
    @State private var day: LiveQuery<NutritionDay> = NutritionTab.query(for: Day.key())
    @State private var adding: Meal?
    @State private var manual = false
    @State private var profile = ProfileStore.load()
    /// Le profil peut changer ailleurs (onglet Plus, sauvegarde restaurée) : on ne garde pas une vieille copie.
    @AppStorage("bodyProfile") private var profileData: Data?
    @State private var editingProfile = false
    @State private var showWeek = false
    @AppStorage("aiFeatures") private var aiFeatures = true
    @State private var estimating = false
    @State private var editing: FoodEntry?
    @State private var copyingMeals: Set<Meal>?
    @State private var quickProtein = false
    @State private var showNeeds = false

    private static func query(for key: String) -> LiveQuery<NutritionDay> {
        LiveQuery(NutritionDay(day: key, entries: [], waterMl: 0)) { db in try NutritionDay.load(key, db) }
    }

    private var service: NutritionService { NutritionService() }

    var body: some View {
        let today = day.value
        let needs = Nutrition.needs(profile: profile, weightKg: today.weight)
        let totals = today.totals

        NavigationStack {
            List {
                if !Calendar.current.isDateInToday(date) {
                    Section {
                        Button { goToToday() } label: { Label("Revenir à aujourd'hui", systemImage: "arrow.uturn.left") }
                    }
                }
                Section {
                    DayHeader(totals: totals, needs: needs, explain: { showNeeds = true }).cardRow()
                    if !needs.missing.isEmpty {
                        Button { editingProfile = true } label: {
                            Label("Pour calculer tes calories, il manque \(needs.missing.joined(separator: ", ")).", systemImage: "exclamationmark.circle")
                                .font(.footnote)
                        }
                    }
                }
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Protéines rapides", systemImage: "bolt.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.pink)
                        HStack(spacing: 8) {
                            ForEach([10, 20, 30], id: \.self) { grams in
                                Button {
                                    attempt { try service.logProtein(grams: grams, label: nil, meal: Meal.at(.now), day: today.day) }
                                } label: {
                                    Text("+\(grams) g").monospacedDigit().frame(maxWidth: .infinity)
                                }
                            }
                            // Une autre quantité, avec un nom (« Shaker »).
                            Button { quickProtein = true } label: { Image(systemName: "ellipsis") }
                                .accessibilityLabel("Autre quantité, avec un nom")
                            // Annuler tout de suite un ajout rapide tapé par erreur (la dernière ligne est une ligne de protéines seules).
                            if let last = today.entries.last, Self.isQuickProtein(last) {
                                Button { attempt { try service.undoLastEntry(day: today.day) } } label: { Image(systemName: "arrow.uturn.backward") }
                                    .accessibilityLabel("Annuler le dernier ajout de protéines")
                            }
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .tint(.pink)
                    }
                    .padding(.vertical, 4)
                    WaterRow(ml: today.waterMl, goalL: needs.waterL,
                             add: { ml in attempt { try service.addWater(ml, day: today.day) } },
                             undo: { attempt { try service.undoWater(day: today.day) } })
                }
                ForEach(Meal.allCases) { meal in
                    let entries = today.entries(for: meal)
                    Section {
                        ForEach(entries) { entry in entryRow(entry) }
                        Button { adding = meal } label: { Label("Ajouter", systemImage: "plus") }.font(.subheadline)
                    } header: {
                        HStack {
                            Label(meal.label, systemImage: meal.symbol)
                            Spacer()
                            if !entries.isEmpty {
                                Text("\(Int(entries.reduce(0) { $0 + ($1.kcal ?? 0) })) kcal").monospacedDigit()
                            }
                            Menu {
                                Button { attempt { try service.copyMeal(meal, from: previousDay(today.day), to: today.day) } } label: {
                                    Label("Recopier celui de la veille", systemImage: "doc.on.doc")
                                }
                                Button { copyingMeals = [meal] } label: {
                                    Label("Recopier celui d'un autre jour", systemImage: "calendar")
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 32).contentShape(.rect)
                            }
                            .accessibilityLabel("Recopier : \(meal.label)")
                        }
                    }
                }
                if !today.unsorted.isEmpty {
                    Section("Autres") {
                        ForEach(today.unsorted) { entry in entryRow(entry) }
                    }
                }
                Section {
                    Button { copyingMeals = [] } label: { Label("Copier un jour", systemImage: "doc.on.doc") }
                    Button { showNeeds = true } label: { Label("Le calcul de tes besoins", systemImage: "function") }
                    NavigationLink { RecipesView() } label: { Label("Mes recettes", systemImage: "frying.pan") }
                    NavigationLink { MyFoodsView() } label: { Label("Mes aliments", systemImage: "carrot") }
                    NavigationLink { NutritionGuideView() } label: { Label("Guide nutrition", systemImage: "book") }
                    if aiFeatures {
                        Button { estimating = true } label: { Label("Estimer un repas (IA)", systemImage: "wand.and.stars") }
                        NavigationLink { MealPlanView() } label: { Label("Préparer mes repas (IA)", systemImage: "fork.knife.circle") }
                    }
                }
                Section {
                    Text("Valeurs : \(Foods.ciqualSource) Produits scannés : Open Food Facts (ODbL).")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
            }
            .navigationTitle(Calendar.current.isDateInToday(date) ? "Aujourd'hui" : date.formatted(.dateTime.weekday(.wide).day().month()))
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button { shift(-1) } label: { Label("Jour précédent", systemImage: "chevron.left") }
                    Button { shift(1) } label: { Label("Jour suivant", systemImage: "chevron.right") }.disabled(Calendar.current.isDateInToday(date))
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showWeek = true } label: { Label("Ma semaine", systemImage: "chart.bar.xaxis") }
                    Button { manual = true } label: { Label("Saisie libre", systemImage: "square.and.pencil") }
                    Button { editingProfile = true } label: { Label("Profil", systemImage: "slider.horizontal.3") }
                }
            }
            .sheet(item: $adding) { meal in FoodSearchView(meal: meal, day: today.day) }
            .sheet(isPresented: $showWeek) { NutritionWeekView(profile: profile) }
            .sheet(isPresented: $estimating) { EstimateMealView(meal: Meal.at(.now), day: today.day) }
            .sheet(item: $editing) { entry in FoodEntryEditor(entry: entry) }
            .sheet(isPresented: Binding(get: { copyingMeals != nil }, set: { if !$0 { copyingMeals = nil } })) {
                CopyDayView(target: today.day, meals: copyingMeals ?? [])
            }
            .sheet(isPresented: $quickProtein) {
                QuickProteinView(day: today, goal: needs.protein).presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showNeeds, onDismiss: { profile = ProfileStore.load() }) { NeedsView(weightKg: today.weight) }
            .onChange(of: day.value) { _, _ in Task { await ReminderService.refresh() } }
            .onChange(of: router.mealToLog) { _, meal in
                guard let meal else { return }
                goToToday()
                adding = meal
                router.mealToLog = nil
            }
            .onChange(of: scenePhase) { _, phase in if phase == .active { catchUp() } }
            .onChange(of: isAdding) { _, open in if !open { catchUp() } }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                catchUp()
            }
            .onAppear {
                catchUp()
                if let meal = router.mealToLog { adding = meal; router.mealToLog = nil }
            }
            .onChange(of: profileData) { profile = ProfileStore.load() }
            .sheet(isPresented: $manual) { ManualEntryView(day: today.day).presentationDetents([.medium, .large]) }
            .sheet(isPresented: $editingProfile, onDismiss: { profile = ProfileStore.load() }) {
                NavigationStack {
                    ProfileForm(profile: $profile)
                        .toolbar { Button("OK") { ProfileStore.save(profile); editingProfile = false } }
                }
            }
        }
    }

    /// Une ligne du journal : toucher pour la corriger, glisser pour la corriger ou la retirer.
    private func entryRow(_ entry: FoodEntry) -> some View {
        Button { editing = entry } label: { EntryRow(entry: entry) }
            .tint(.primary)
            .swipeActions {
                Button(role: .destructive) { attempt { try service.delete(entry) } } label: { Label("Supprimer", systemImage: "trash") }
                Button { editing = entry } label: { Label("Modifier", systemImage: "pencil") }
            }
    }

    /// Une ligne de l'ajout rapide : des protéines seules, sans aliment derrière.
    private static func isQuickProtein(_ entry: FoodEntry) -> Bool {
        (entry.protein ?? 0) > 0 && entry.kcal == nil && entry.carbs == nil && entry.fat == nil && entry.foodRef == nil
    }

    private func previousDay(_ key: String) -> String {
        Day.key(Calendar.current.date(byAdding: .day, value: -1, to: Day.date(key) ?? .now) ?? .now)
    }

    private func shift(_ days: Int) {
        date = Calendar.current.date(byAdding: .day, value: days, to: date) ?? date
        day = Self.query(for: Day.key(date))
        followsToday = Calendar.current.isDateInToday(date)
    }

    /// Une feuille qui note dans le jour affiché est ouverte : on ne change pas de jour sous elle.
    private var isAdding: Bool {
        adding != nil || manual || estimating || copyingMeals != nil || quickProtein
    }

    /// Passe au nouveau jour après minuit, si l'écran montrait aujourd'hui.
    private func catchUp() {
        if followsToday, !isAdding { goToToday() }
    }

    private func goToToday() {
        date = .now
        followsToday = true
        if day.value.day != Day.key() { day = Self.query(for: Day.key()) }
    }
}

/// Le jour : l'anneau des calories, puis les protéines, glucides et lipides.
private struct DayHeader: View {
    let totals: Macros
    let needs: Needs
    /// Ouvre « Tes besoins » : le détail du calcul.
    var explain: () -> Void
    @ScaledMetric(relativeTo: .title) private var ring: CGFloat = 112

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 18) {
                ZStack {
                    Circle().stroke(Color.fonte.opacity(0.18), lineWidth: 12)
                    Circle()
                        .trim(from: 0, to: min(1, totals.kcal / max(needs.kcal ?? totals.kcal, 1)))
                        .stroke(Color.fonte.gradient, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("\(Int(totals.kcal))").font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.5)
                        Text("kcal").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(14)
                }
                .frame(width: ring, height: ring)
                .animation(.smooth, value: totals.kcal)
                VStack(alignment: .leading, spacing: 4) {
                    if let kcal = needs.kcal {
                        let left = kcal - totals.kcal
                        Text(left >= 0 ? "Il reste" : "Au-dessus de").font(.subheadline).foregroundStyle(.secondary)
                        Text("\(Int(abs(left))) kcal").font(.title2.bold()).monospacedDigit()
                            .foregroundStyle(left >= 0 ? Color.primary : Color.orange)
                        Text("sur \(Int(kcal)) kcal").font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Text("Objectif à calculer").font(.headline)
                        Text("Complète ton profil.").font(.footnote).foregroundStyle(.secondary)
                    }
                    // Sans style de liste : seul ce bouton répond, pas toute la carte.
                    Button(action: explain) { Label("Tes besoins", systemImage: "info.circle") }
                        .font(.footnote)
                        .buttonStyle(.borderless)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 14) {
                macro("Protéines", totals.protein, needs.protein, .pink)
                macro("Glucides", totals.carbs, needs.carbs, .blue)
                macro("Lipides", totals.fat, needs.fat, .orange)
            }
        }
        .padding(18)
        .cardBackground()
    }

    private func macro(_ name: String, _ value: Double, _ goal: Double?, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text("\(Int(value))\(goal.map { " / \(Int($0))" } ?? "") g").font(.subheadline.bold()).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
            ProgressView(value: min(value, goal ?? max(value, 1)), total: goal ?? max(value, 1)).tint(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// L'eau du jour, avec les boutons +25 cl et +50 cl sous la quantité.
private struct WaterRow: View {
    let ml: Int
    let goalL: Double?
    var add: (Int) -> Void
    var undo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label {
                    Text("Eau")
                } icon: {
                    Image(systemName: "drop.fill").foregroundStyle(.cyan)
                }
                .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(Format.number(Double(ml) / 1000, maxDecimals: 2)) L\(goalL.map { " / \(Format.number($0)) L" } ?? "")")
                    .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            if let goalL, goalL > 0 {
                ProgressView(value: min(Double(ml) / 1000, goalL), total: goalL).tint(.cyan)
            }
            HStack(spacing: 8) {
                Button { add(250) } label: { Text("+25 cl").frame(maxWidth: .infinity) }
                Button { add(500) } label: { Text("+50 cl").frame(maxWidth: .infinity) }
                if ml > 0 {
                    Button { undo() } label: { Image(systemName: "arrow.uturn.backward") }
                        .accessibilityLabel("Annuler le dernier ajout d'eau")
                }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
        }
        .padding(.vertical, 4)
    }
}

private struct EntryRow: View {
    let entry: FoodEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(entry.label).lineLimit(2)
                Spacer()
                if let kcal = entry.kcal { Text("\(Int(kcal)) kcal").monospacedDigit().foregroundStyle(.secondary) }
            }
            Text([entry.protein.map { "P \(Format.number($0, maxDecimals: 0)) g" }, entry.carbs.map { "G \(Format.number($0, maxDecimals: 0)) g" },
                  entry.fat.map { "L \(Format.number($0, maxDecimals: 0)) g" }].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Saisie libre : ce qu'on sait d'un repas (au moins les calories ou une macro).
struct ManualEntryView: View {
    @Environment(\.dismiss) private var dismiss
    let day: String
    @State private var label = ""
    @State private var meal: Meal = Meal.at(.now)
    @State private var kcal: Double?
    @State private var protein: Double?
    @State private var carbs: Double?
    @State private var fat: Double?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Quoi ? (ex. shaker de whey)", text: $label)
                Picker("Repas", selection: $meal) { ForEach(Meal.allCases) { Text($0.label).tag($0) } }
                Section {
                    field("Calories", $kcal, "kcal")
                    field("Protéines", $protein, "g")
                    field("Glucides", $carbs, "g")
                    field("Lipides", $fat, "g")
                } footer: {
                    Text("Juste des protéines ? Remplis seulement cette ligne.")
                }
            }
            .navigationTitle("Saisie libre")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") {
                        let macros = Macros(kcal: kcal ?? 0, protein: protein ?? 0, carbs: carbs ?? 0, fat: fat ?? 0)
                        attempt { try NutritionService().logManual(label: label.isEmpty ? "Saisie libre" : label, macros: macros, meal: meal, day: day) }
                        dismiss()
                    }
                    .disabled([kcal, protein, carbs, fat].allSatisfy { ($0 ?? 0) <= 0 })
                }
            }
        }
    }

    private func field(_ name: String, _ value: Binding<Double?>, _ unit: String) -> some View {
        LabeledContent(name) {
            HStack {
                TextField("0", value: value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                Text(unit).foregroundStyle(.secondary)
            }
        }
    }
}
