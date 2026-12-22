import AVFoundation
import SwiftUI
import GRDB
import VisionKit
import FonteKit

/// Ajouter un aliment : recherche dans Ciqual (3 400 aliments), récents, favoris, ou scan du code-barres.
struct FoodSearchView: View {
    @Environment(\.dismiss) private var dismiss
    let meal: Meal
    let day: String

    @State private var search = ""
    @State private var results: [Food] = []
    @State private var recipes: [RecipeDetail] = []
    @State private var chosenRecipe: RecipeDetail?
    @State private var recents: [FoodEntry] = []
    @State private var chosen: Food?
    @State private var scanning = false
    @State private var scanMessage: String?
    @State private var cameraDenied = false
    /// La feuille reste ouverte après un ajout : un repas a souvent plusieurs aliments.
    @State private var added = 0
    @State private var lastAdded = ""
    @Environment(\.openURL) private var openURL
    @State private var creatingFood = false
    @State private var estimating = false
    @AppStorage("aiFeatures") private var aiFeatures = true

    var body: some View {
        NavigationStack {
            List {
                if let scanMessage { Section { Text(scanMessage).foregroundStyle(.secondary) } }
                if cameraDenied {
                    Section {
                        Text("Fonte n'a pas accès à la caméra : le scan du code-barres ne peut pas s'ouvrir.").foregroundStyle(.secondary)
                        Button("Ouvrir les réglages") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    }
                }
                if search.isEmpty && !recents.isEmpty {
                    Section("Récents") {
                        ForEach(recents) { entry in
                            Button {
                                attempt {
                                    try NutritionService().repeatEntry(entry, meal: meal, day: day)
                                    noteAdded(entry.label)
                                }
                            } label: {
                                HStack {
                                    Text(entry.label).lineLimit(1)
                                    Spacer()
                                    if let kcal = entry.kcal { Text("\(Int(kcal)) kcal").foregroundStyle(.secondary) }
                                    Image(systemName: "plus.circle.fill").foregroundStyle(.fonte)
                                }
                            }
                            .tint(.primary)
                        }
                    }
                }
                if !recipes.isEmpty {
                    Section("Mes recettes") {
                        ForEach(recipes) { detail in
                            Button { chosenRecipe = detail } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Label(detail.recipe.name, systemImage: "frying.pan").lineLimit(2)
                                    Text("\(Int(detail.perServing.kcal)) kcal · P \(Format.number(detail.perServing.protein, maxDecimals: 0)) g par portion")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .tint(.primary)
                        }
                    }
                }
                Section(search.isEmpty ? "Favoris" : "Aliments") {
                    if results.isEmpty {
                        Text(search.isEmpty ? "Ajoute des favoris avec l'étoile." : "Rien trouvé. Essaie un autre mot, ou scanne le code-barres.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(results) { food in
                        Button { chosen = food } label: { FoodRow(food: food) }
                            .tint(.primary)
                            .swipeActions {
                                Button { attempt { try NutritionService().toggleFavorite(food) }; Task { await load() } } label: {
                                    Image(systemName: food.isFavorite ? "star.slash" : "star")
                                }
                                .tint(.yellow)
                            }
                    }
                }
                Section {
                    if aiFeatures {
                        Button { estimating = true } label: { Label("Décrire le repas, l'IA estime", systemImage: "wand.and.stars") }
                    }
                    Button { creatingFood = true } label: { Label("Créer un aliment (étiquette, plat maison)", systemImage: "plus.square.on.square") }
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Poulet, riz, skyr…")
            .navigationTitle(meal.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(added > 0 ? "Terminé" : "Fermer") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { Task { await scan() } } label: { Label("Scanner un code-barres", systemImage: "barcode.viewfinder") }
                        .disabled(!DataScannerViewController.isSupported)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if added > 0 {
                    Label(added == 1 ? "Ajouté : \(lastAdded)" : "\(added) ajoutés, dernier : \(lastAdded)", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.medium)).lineLimit(1)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .glassBackground(in: Capsule())
                        .padding(.horizontal).padding(.bottom, 8)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: added)
            .sensoryFeedback(.success, trigger: added)
            .task(id: search) { await load() }
            .sheet(isPresented: $estimating) { EstimateMealView(meal: meal, day: day) }
            .sheet(item: $chosenRecipe) { detail in
                RecipeLogView(detail: detail, meal: meal, day: day) { noteAdded(detail.recipe.name) }.presentationDetents([.medium, .large])
            }
            .sheet(item: $chosen) { food in
                FoodAmountView(food: food, meal: meal, day: day) { noteAdded(food.name) }.presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $creatingFood, onDismiss: { Task { await load() } }) {
                CustomFoodView(initialName: search).presentationDetents([.medium, .large])
            }
            .fullScreenCover(isPresented: $scanning) {
                BarcodeScanner { code in
                    scanning = false
                    Task { await lookup(code) }
                } cancel: {
                    scanning = false
                }
                .ignoresSafeArea()
            }
        }
    }

    /// Un aliment vient d'être noté : on le dit, et la recherche repart à vide pour le suivant.
    private func noteAdded(_ label: String) {
        lastAdded = label
        added += 1
        search = ""
        scanMessage = nil
    }

    private func scan() async {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .notDetermined: cameraDenied = !(await AVCaptureDevice.requestAccess(for: .video))
        case .denied, .restricted: cameraDenied = true
        default: cameraDenied = false
        }
        if !cameraDenied { scanMessage = nil; scanning = true }
    }

    private func load() async {
        let term = search
        let database = AppDatabase.shared
        results = (try? await database.writer.read { db in try Queries.searchFoods(term, db) }) ?? []
        recipes = (try? await database.writer.read { db in try RecipeDetail.all(db, matching: term) }) ?? []
        if recents.isEmpty { recents = (try? await database.writer.read { db in try Queries.recentFoods(db) }) ?? [] }
    }

    private func lookup(_ code: String) async {
        scanMessage = "Recherche du produit \(code)…"
        do {
            if let food = try await NutritionService().product(barcode: code) {
                scanMessage = nil
                chosen = food
            } else {
                scanMessage = "Produit \(code) inconnu d'Open Food Facts, ou sans valeurs nutritionnelles. Utilise la saisie libre."
            }
        } catch {
            scanMessage = "Pas de réseau pour chercher le produit. Réessaie plus tard."
        }
    }
}

private struct FoodRow: View {
    let food: Food
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                if food.isFavorite { Image(systemName: "star.fill").foregroundStyle(.yellow).font(.caption) }
                Text(food.name).lineLimit(2)
            }
            Text("\(Int(food.kcal)) kcal · P \(Format.number(food.protein, maxDecimals: 1)) · G \(Format.number(food.carbs, maxDecimals: 1)) · L \(Format.number(food.fat, maxDecimals: 1)) pour 100 g")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Combien ? En grammes, ou en portions habituelles (1 œuf, 1 pot…).
struct FoodAmountView: View {
    @Environment(\.dismiss) private var dismiss
    let food: Food
    let meal: Meal
    let day: String
    var done: () -> Void

    @State private var portion: Foods.Portion?
    @State private var count: Double = 1
    @State private var grams: Double = 100

    private var portions: [Foods.Portion] { food.portions }
    private var totalGrams: Double { portion.map { $0.grams * count } ?? grams }

    var body: some View {
        let macros = Foods.amount(per100: food.per100, grams: totalGrams)
        NavigationStack {
            Form {
                Section {
                    Text(food.name).font(.headline)
                    if !portions.isEmpty {
                        Picker("Unité", selection: $portion) {
                            Text("Grammes").tag(Foods.Portion?.none)
                            ForEach(portions) { Text("\($0.label) (\(Format.number($0.grams)) g)").tag(Optional($0)) }
                        }
                    }
                    if let portion {
                        Stepper("\(Format.number(count)) × \(portion.label)", value: $count, in: 0.5...20, step: 0.5)
                    } else {
                        LabeledContent("Quantité") {
                            HStack {
                                TextField("100", value: $grams, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                Text("g").foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section("Ça fait") {
                    LabeledContent("Calories", value: "\(Int(macros.kcal)) kcal")
                    LabeledContent("Protéines", value: "\(Format.number(macros.protein)) g")
                    LabeledContent("Glucides", value: "\(Format.number(macros.carbs)) g")
                    LabeledContent("Lipides", value: "\(Format.number(macros.fat)) g")
                }
            }
            .navigationTitle(meal.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") {
                        attempt {
                            try NutritionService().log(food, grams: totalGrams, portion: portion, count: count, meal: meal, day: day)
                            done()
                        }
                        dismiss()
                    }
                    .disabled(totalGrams <= 0)
                }
            }
            .onAppear { if portion == nil, let first = portions.first { portion = first } }
        }
    }
}

/// Le scan du code-barres (caméra, VisionKit).
struct BarcodeScanner: UIViewControllerRepresentable {
    var found: (String) -> Void
    var cancel: () -> Void

    func makeUIViewController(context: Context) -> UINavigationController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce])],
                                                qualityLevel: .balanced, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        scanner.navigationItem.title = "Scanne le code-barres"
        scanner.navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { _ in cancel() })
        try? scanner.startScanning()
        return UINavigationController(rootViewController: scanner)
    }

    func updateUIViewController(_ controller: UINavigationController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(found: found) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let found: (String) -> Void
        private var done = false
        init(found: @escaping (String) -> Void) { self.found = found }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in items {
                if case .barcode(let barcode) = item, let value = barcode.payloadStringValue {
                    done = true
                    scanner.stopScanning()
                    found(value)
                    return
                }
            }
        }
    }
}

/// Un aliment à soi : on recopie l'étiquette (valeurs pour 100 g). Il arrive dans les favoris.
struct CustomFoodView: View {
    @Environment(\.dismiss) private var dismiss
    var initialName: String = ""
    /// Un aliment à soi déjà enregistré, à corriger.
    var food: Food?
    @State private var name = ""
    @State private var kcal: Double?
    @State private var protein: Double?
    @State private var carbs: Double?
    @State private var fat: Double?
    @State private var portionLabel = ""
    @State private var portionGrams: Double?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nom (ex. Skyr nature Siggi's)", text: $name)
                Section {
                    field("Calories", $kcal, "kcal")
                    field("Protéines", $protein, "g")
                    field("Glucides", $carbs, "g")
                    field("Lipides", $fat, "g")
                } header: {
                    Text("Pour 100 g")
                } footer: {
                    Text("Recopie le tableau de l'étiquette, colonne « pour 100 g ».")
                }
                Section {
                    TextField("Nom (ex. 1 barre, 1 pot)", text: $portionLabel)
                    field("Poids", $portionGrams, "g")
                } header: {
                    Text("Portion habituelle (facultatif)")
                } footer: {
                    Text("Proposée quand tu ajoutes cet aliment, pour ne pas avoir à peser.")
                }
            }
            .navigationTitle(food == nil ? "Nouvel aliment" : "Mon aliment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        let per100 = Macros(kcal: kcal ?? 0, protein: protein ?? 0, carbs: carbs ?? 0, fat: fat ?? 0)
                        let label = portionLabel.trimmingCharacters(in: .whitespaces)
                        let portion = (!label.isEmpty && (portionGrams ?? 0) > 0) ? Foods.Portion(label: label, grams: portionGrams!) : nil
                        attempt {
                            try NutritionService().saveCustomFood(name: name.trimmingCharacters(in: .whitespaces), per100: per100,
                                                                  portion: portion, replacing: food)
                        }
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || kcal == nil)
                }
            }
            .onAppear {
                if let food {
                    name = food.name; kcal = food.kcal; protein = food.protein; carbs = food.carbs; fat = food.fat
                    portionLabel = food.portionLabel ?? ""; portionGrams = food.portionGrams
                } else if name.isEmpty {
                    name = initialName
                }
            }
        }
    }

    private func field(_ label: String, _ value: Binding<Double?>, _ unit: String) -> some View {
        LabeledContent(label) {
            HStack {
                TextField("0", value: value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                Text(unit).foregroundStyle(.secondary)
            }
        }
    }
}
