import SwiftUI
import AuthenticationServices
import GRDB
import FonteKit

/// Plus : la bibliothèque (entraînement, nutrition), le compte, et une page de réglages.
struct MoreTab: View {
    @AppStorage("aiFeatures") private var aiFeatures = true

    var body: some View {
        NavigationStack {
            List {
                if aiFeatures {
                    Section {
                        NavigationLink { CoachView() } label: {
                            Label("Coach IA", systemImage: "bubble.left.and.text.bubble.right")
                        }
                    } footer: {
                        Text("Il connaît tes séances, tes records et ta nutrition (compte Fonte connecté).")
                    }
                }
                Section("Entraînement") {
                    NavigationLink { RoutinesView() } label: { Label("Programmes", systemImage: "list.bullet.rectangle") }
                    NavigationLink { ExerciseList() } label: { Label("Exercices", systemImage: "dumbbell") }
                    NavigationLink { OneRepMaxView() } label: { Label("Calculateur 1RM", systemImage: "function") }
                    NavigationLink { PlatesSheet(target: 60) } label: { Label("Disques à charger", systemImage: "circle.grid.2x1") }
                }
                Section("Nutrition") {
                    NavigationLink { MyFoodsView() } label: { Label("Mes aliments", systemImage: "carrot") }
                    NavigationLink { RecipesView() } label: { Label("Mes recettes", systemImage: "frying.pan") }
                    NavigationLink { NutritionGuideView() } label: { Label("Guide nutrition", systemImage: "book") }
                    if aiFeatures {
                        NavigationLink { MealPlanView() } label: { Label("Préparer mes repas (IA)", systemImage: "fork.knife.circle") }
                    }
                }
                Section {
                    NavigationLink { RemindersView() } label: { Label("Rappels", systemImage: "bell.badge") }
                    NavigationLink { AccountView() } label: {
                        LabeledContent {
                            Text(SyncService.shared.isConnected ? "Connecté" : "Non connecté")
                        } label: {
                            Label("Compte Fonte", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    NavigationLink { SettingsView() } label: { Label("Réglages", systemImage: "gearshape") }
                    NavigationLink { AboutView() } label: { Label("À propos", systemImage: "info.circle") }
                }
            }
            .navigationTitle("Plus")
        }
    }
}

/// Tous les réglages, dans une seule page.
struct SettingsView: View {
    @State private var profile = ProfileStore.load()
    /// Le profil peut changer ailleurs (onglet Nutrition, sauvegarde restaurée) : on ne garde pas une vieille copie.
    @AppStorage("bodyProfile") private var profileData: Data?
    @AppStorage("aiFeatures") private var aiFeatures = true

    var body: some View {
        List {
            Section("Toi") {
                NavigationLink {
                    ProfileForm(profile: $profile).onDisappear { ProfileStore.save(profile) }
                } label: {
                    LabeledContent {
                        Text(profile.goal?.label ?? "À choisir")
                    } label: {
                        Label("Profil et objectifs", systemImage: "person.crop.circle")
                    }
                }
                NavigationLink { AccountSettingsView() } label: { Label("Compte et planning", systemImage: "calendar.badge.clock") }
                NavigationLink { PublicProfileView() } label: { Label("Profil public", systemImage: "person.2") }
            }
            Section("Entraînement") {
                NavigationLink { WorkoutSettingsView() } label: { Label("Séance", systemImage: "figure.strengthtraining.traditional") }
                NavigationLink { HealthSettingsView() } label: { Label("Apple Santé et Apple Watch", systemImage: "heart.fill") }
                NavigationLink { CalendarSettingsView() } label: { Label("Calendrier", systemImage: "calendar") }
            }
            Section("Application") {
                NavigationLink { AISettingsView() } label: {
                    LabeledContent {
                        Text(aiFeatures ? "Activée" : "Coupée")
                    } label: {
                        Label("Intelligence artificielle", systemImage: "sparkles")
                    }
                }
                NavigationLink { DataView() } label: { Label("Mes données (export, import)", systemImage: "externaldrive") }
            }
        }
        .navigationTitle("Réglages")
        .onChange(of: profileData) { profile = ProfileStore.load() }
    }
}

/// Les séances types, dans l'ordre de la rotation.
struct RoutinesView: View {
    @State private var data = LiveQuery<(routines: [RoutineDetail], next: Int64?)>(([], nil)) { db in
        (try Queries.routines(db), try Queries.nextRoutineId(db))
    }
    @State private var showPrograms = false

    var body: some View {
        List {
            Section {
                ForEach(data.value.routines) { detail in
                    NavigationLink { RoutineEditor(routineId: detail.routine.id) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(detail.routine.name).font(.headline)
                                if detail.routine.id == data.value.next {
                                    Text("Prochaine").font(.caption.bold()).foregroundStyle(.fonte)
                                }
                            }
                            Text(detail.items.map(\.exercise.name).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                }
                NavigationLink { RoutineEditor(routineId: nil) } label: { Label("Nouvelle séance type", systemImage: "plus") }
            } footer: {
                Text("Les séances tournent dans cet ordre. Pour le changer, va dans Séance, puis « Ordre de la rotation ».")
            }
            Section {
                Button { showPrograms = true } label: { Label("Installer un programme tout fait", systemImage: "square.and.arrow.down") }
            }
        }
        .navigationTitle("Programmes")
        .sheet(isPresented: $showPrograms) { ProgramPicker() }
    }
}

/// Calculateur 1RM : d'une série (charge × reps), le 1RM estimé et la charge à chaque pourcentage. Comme le site.
struct OneRepMaxView: View {
    @State private var weight: Double?
    @State private var reps: Int?
    @AppStorage("barWeight") private var bar: Double = 20

    private static let percents: [Double] = [100, 95, 90, 85, 80, 75, 70, 65, 60, 50]

    var body: some View {
        let oneRM = Training.e1rm(weight: weight ?? 0, reps: reps ?? 0)
        Form {
            Section("Ta série") {
                LabeledContent("Charge (kg)") {
                    TextField("100", value: $weight, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                LabeledContent("Répétitions") {
                    TextField("5", value: $reps, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
                Picker("Barre", selection: $bar) {
                    ForEach([20.0, 15, 10, 7.5], id: \.self) { Text(Format.kg($0)).tag($0) }
                }
            }
            if oneRM > 0 {
                Section {
                    LabeledContent("1RM estimé") { Text(Format.kg(oneRM)).font(.title3.bold()).foregroundStyle(.fonte) }
                    ForEach(Self.percents, id: \.self) { percent in
                        let load = Training.round(oneRM * percent / 100, step: 2.5)
                        LabeledContent {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(Format.kg(load)).bold().monospacedDigit()
                                if let plates = Training.plates(total: load, bar: bar) {
                                    Text("\(Format.plates(plates)) par côté").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        } label: {
                            Text("\(Int(percent)) % · \(Training.reps(atPercent: percent)) rép.").monospacedDigit()
                        }
                    }
                } footer: {
                    Text("Repères : 85 % et plus pour la force, 65 à 80 % pour le volume, 50 à 60 % pour la technique et l'échauffement.")
                }
            }
        }
        .navigationTitle("Calculateur 1RM")
    }
}

/// Les aliments à soi (étiquettes recopiées), valeurs pour 100 g.
struct MyFoodsView: View {
    @State private var foods = LiveQuery<[Food]>([]) { db in
        try Food.filter(sql: "ref LIKE 'mine:%'").order(sql: "name COLLATE NOCASE").fetchAll(db)
    }
    @State private var creating = false
    @State private var editing: Food?

    var body: some View {
        List {
            ForEach(foods.value) { food in
                Button { editing = food } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(food.name)
                        Text("\(Int(food.kcal)) kcal · P \(Format.number(food.protein, maxDecimals: 0)) g · G \(Format.number(food.carbs, maxDecimals: 0)) g · L \(Format.number(food.fat, maxDecimals: 0)) g pour 100 g")
                            .font(.caption).foregroundStyle(.secondary)
                        if let label = food.portionLabel, let grams = food.portionGrams {
                            Text("Portion : \(label) (\(Format.number(grams)) g)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .tint(.primary)
            }
            .onDelete { offsets in
                let shown = foods.value
                for index in offsets {
                    let food = shown[index]
                    attempt { _ = try AppDatabase.shared.writer.write { db in try food.delete(db) } }
                }
            }
        }
        .navigationTitle("Mes aliments")
        .overlay {
            if foods.value.isEmpty {
                ContentUnavailableView("Pas encore d'aliment à toi", systemImage: "carrot",
                                       description: Text("Recopie l'étiquette d'un produit pour le retrouver dans tes favoris."))
            }
        }
        .toolbar { Button { creating = true } label: { Label("Nouvel aliment", systemImage: "plus") } }
        .sheet(isPresented: $creating) { CustomFoodView() }
        .sheet(item: $editing) { food in CustomFoodView(food: food) }
    }
}

/// Les réglages de la séance.
struct WorkoutSettingsView: View {
    @AppStorage("barWeight") private var bar: Double = 20
    @AppStorage("restBeeps") private var beeps = true
    @AppStorage(DeloadPlan.weeksKey) private var deloadEvery = 0
    @State private var cycleChanged = 0

    var body: some View {
        Form {
            Section {
                Picker("Semaine de décharge", selection: Binding(get: { deloadEvery }, set: { weeks in
                    if deloadEvery == 0 && weeks > 0 { DeloadPlan.restart() }
                    deloadEvery = weeks
                })) {
                    Text("Jamais").tag(0)
                    ForEach([3, 4, 5, 6, 8], id: \.self) { Text("Après \($0) semaines").tag($0) }
                }
                if deloadEvery > 0 {
                    let _ = cycleChanged
                    LabeledContent("Cette semaine", value: DeloadPlan.isDeloadWeek() ? String(localized: "Décharge") : String(localized: "Semaine \(DeloadPlan.week()) sur \(deloadEvery)"))
                    if !DeloadPlan.isDeloadWeek() {
                        Button("Faire la décharge cette semaine") { DeloadPlan.deloadThisWeek(); cycleChanged += 1 }
                    }
                    Button("Repartir en semaine 1") { DeloadPlan.restart(); cycleChanged += 1 }
                }
            } header: {
                Text("Périodisation")
            } footer: {
                Text("Des cycles de progression, puis une semaine plus légère pour récupérer : charges −10 % et une série de moins par exercice. Les charges suivantes repartent de celles d'avant la décharge. Fatigue, douleurs ou stagnation : fais-la plus tôt.")
            }
            Section {
                Picker("Barre", selection: $bar) {
                    ForEach([20.0, 15, 10, 7.5], id: \.self) { Text(Format.kg($0)).tag($0) }
                }
            } footer: {
                Text("Sert au calcul des disques et de l'échauffement automatique.")
            }
            Section {
                Toggle("Bips de fin de repos", isOn: $beeps)
                Button("Écouter") { RestSound.play() }
            } footer: {
                Text("Trois bips puis un long, pile à la fin du repos. App ouverte, ils passent par-dessus ta musique et même en mode silencieux. App fermée, c'est la notification qui sonne (pas en mode silencieux).")
            }
        }
        .navigationTitle("Séance")
    }
}

/// Apple Santé : la connexion, l'import des pesées, et ce que fait la montre.
struct HealthSettingsView: View {
    @Environment(HealthService.self) private var health

    var body: some View {
        Form {
            Section {
                if health.isAuthorized {
                    Label("Apple Santé connecté", systemImage: "heart.fill").foregroundStyle(.pink)
                    Button { Task { await health.importWeights() } } label: {
                        Label("Importer mes pesées de Santé", systemImage: "square.and.arrow.down")
                    }
                } else {
                    Button { Task { await health.requestAuthorization() } } label: {
                        Label("Connecter Apple Santé", systemImage: "heart.fill")
                    }
                }
                if let error = health.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.footnote)
                }
            } footer: {
                Text("Ta montre envoie la fréquence cardiaque à Santé : Fonte la relit pour chaque série. Le repos s'affiche sur ta montre (Smart Stack) pendant la séance. Pour une fréquence cardiaque continue, lance aussi « Musculation traditionnelle » dans l'app Exercice de la montre : Fonte n'enregistrera pas la séance en double.")
            }
        }
        .navigationTitle("Apple Santé")
    }
}

/// Recopier les séances faites dans le Calendrier d'iOS.
struct CalendarSettingsView: View {
    @AppStorage(CalendarService.enabledKey) private var enabled = false
    @State private var denied = false

    var body: some View {
        Form {
            Section {
                Toggle("Ajouter mes séances au Calendrier", isOn: Binding(get: { enabled }, set: { on in
                    if on {
                        Task { denied = !(await CalendarService.enable()) }
                    } else {
                        CalendarService.disable()
                    }
                }))
                if denied {
                    Label("Accès refusé. Autorise Fonte dans Réglages, Confidentialité, Calendriers.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red).font(.footnote)
                }
            } footer: {
                Text("Chaque séance terminée arrive dans un calendrier « Fonte », avec ses séries et son volume, et suit tes modifications de l'historique. Couper retire ce calendrier. Tes prochaines séances prévues sont dans l'agenda abonné (Compte et planning).")
            }
        }
        .navigationTitle("Calendrier")
    }
}

/// La version, et d'où viennent les données.
struct AboutView: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    var body: some View {
        List {
            Section {
                LabeledContent("Version", value: version)
                NavigationLink { ChangelogView() } label: { Label("Nouveautés", systemImage: "sparkles") }
                Link(destination: SyncService.server) {
                    Label("Fonte sur le web", systemImage: "globe")
                }
            } footer: {
                Text("Tout est enregistré sur ton téléphone, et marche sans réseau.")
            }
            Section("Informations légales") {
                Link("Confidentialité", destination: SyncService.server.appending(path: "confidentialite"))
                Link("Conditions d'utilisation", destination: SyncService.server.appending(path: "conditions"))
                Link("Mentions légales", destination: SyncService.server.appending(path: "mentions-legales"))
            }
            Section("Sources") {
                Text(Foods.ciqualSource)
                Text("Produits scannés : Open Food Facts (ODbL).")
                Text("Photos et consignes des exercices : free-exercise-db (domaine public).")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .navigationTitle("À propos")
    }
}

/// Le compte du site : connexion, synchro, déconnexion.
struct AccountView: View {
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    private var sync = SyncService.shared

    var body: some View {
        List {
            Section {
                if sync.isConnected {
                    Button {
                        Task { await sync.sync() }
                    } label: {
                        HStack {
                            Label("Synchroniser maintenant", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            if sync.isSyncing { ProgressView() }
                        }
                    }
                    .disabled(sync.isSyncing)
                    LabeledContent("Dernière synchro") {
                        if let last = sync.lastSync { Text(last, format: .relative(presentation: .named)) } else { Text("Jamais") }
                    }
                    if sync.isOffline {
                        Label(sync.pending > 0 ? "Hors ligne : \(sync.pending) changement\(sync.pending > 1 ? "s" : "") partiront dès que tu captes." : "Hors ligne : rien en attente.",
                              systemImage: "wifi.slash")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else if sync.pending > 0 {
                        LabeledContent("En attente", value: "\(sync.pending)")
                    }
                } else {
                    Button {
                        Task { await sync.connect(with: webAuthenticationSession) }
                    } label: {
                        Label("Se connecter", systemImage: "person.crop.circle.badge.checkmark")
                            .frame(maxWidth: .infinity)
                    }
                    .glassButton(prominent: true)
                    .tint(.fonteFill)
                    .listRowBackground(Color.clear)
                }
                if let error = sync.lastError {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
            } header: {
                Text(sync.serverLabel)
            } footer: {
                Text("Tes séances, programmes, exercices, mesures, repas et aliments perso sont les mêmes sur le site et sur l'iPhone. La synchro est automatique : à chaque changement, au retour du réseau, et régulièrement. Sans réseau, l'app marche quand même. L'eau et les réglages restent sur le téléphone.")
            }
            if !sync.isConnected {
                Section {
                    ServerField()
                } header: {
                    Text("Serveur")
                } footer: {
                    Text("Si tu héberges ton propre Fonte, mets son adresse avant de te connecter. Laisse vide pour \(SyncService.defaultServer.host() ?? "").")
                }
            }
            if sync.isConnected {
                Section {
                    Button("Se déconnecter", role: .destructive) {
                        Task { await sync.disconnect() }
                    }
                } footer: {
                    Text("Tes données restent sur le téléphone et sur le site.")
                }
            }
        }
        .navigationTitle("Compte Fonte")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// L'adresse du serveur, pour qui héberge son propre Fonte. Réglable seulement sans compte connecté.
struct ServerField: View {
    private var sync = SyncService.shared
    @State private var text = SyncService.shared.serverURL == SyncService.defaultServer ? "" : SyncService.shared.serverLabel
    @State private var invalid = false
    @FocusState private var focused: Bool

    var body: some View {
        TextField(SyncService.defaultServer.host() ?? "", text: $text)
            .keyboardType(.URL)
            .textContentType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focused)
            .onSubmit(apply)
            .onChange(of: focused) { _, now in if !now { apply() } }
            .disabled(sync.isConnected)
        if invalid {
            Text("Adresse invalide : il faut un site en https.").font(.footnote).foregroundStyle(.red)
        }
    }

    private func apply() {
        invalid = !sync.setServer(text)
        if !invalid { text = sync.serverURL == SyncService.defaultServer ? "" : sync.serverLabel }
    }
}
