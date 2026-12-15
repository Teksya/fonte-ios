import SwiftUI
import GRDB
import FonteKit

/// Choisir un exercice, dans une feuille : la liste, plus le bouton Fermer.
struct ExercisePicker: View {
    @Environment(\.dismiss) private var dismiss
    var onPick: (Exercise) -> Void

    var body: some View {
        NavigationStack {
            ExerciseList { exercise in
                onPick(exercise)
                dismiss()
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
        }
    }
}

/// La bibliothèque : recherche, filtres par muscle, niveau et matériel, exercices archivés, création d'un exercice à soi.
/// Avec `onPick`, toucher un exercice le choisit (les archivés ne sont pas proposés) ; sans, on ouvre sa fiche (Plus › Exercices).
struct ExerciseList: View {
    /// Tous les exercices, et ceux qui ont déjà servi dans une séance (ils s'archivent au lieu de se supprimer, comme sur le site).
    @State private var data = LiveQuery<(exercises: [Exercise], used: Set<Int64>)>(([], [])) { db in
        let exercises = try Exercise.order(sql: "name COLLATE NOCASE").fetchAll(db)
        let used = try Int64.fetchAll(db, sql: "SELECT DISTINCT exerciseId FROM workoutEntry")
        return (exercises, Set(used))
    }
    var onPick: ((Exercise) -> Void)?

    @State private var search = ""
    @State private var muscle: Muscle?
    @State private var level: Level?
    @State private var equipment: Equipment?
    @State private var showArchived = false
    @State private var creating = false
    @State private var deleting: Exercise?

    private var archivedMode: Bool { onPick == nil && showArchived }
    /// Les actifs, ou les archivés.
    private var shelf: [Exercise] { data.value.exercises.filter { $0.isArchived == archivedMode } }

    private var filtered: [Exercise] {
        shelf.filter { exercise in
            (muscle == nil || exercise.muscle == muscle)
                && (level == nil || exercise.level == level)
                && (equipment == nil || exercise.equipment == equipment)
                && (search.isEmpty || exercise.name.localizedStandardContains(search))
        }
    }

    private var hasFilter: Bool { muscle != nil || level != nil || equipment != nil }

    var body: some View {
        List {
            if onPick == nil {
                Picker("Exercices", selection: $showArchived) {
                    Text("Actifs").tag(false)
                    Text("Archivés").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    chip("Tous", selected: muscle == nil) { muscle = nil }
                    ForEach(Muscle.allCases.filter { m in shelf.contains { $0.muscle == m } }) { m in
                        chip(m.label, selected: muscle == m) { muscle = m }
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    filterMenu("Niveau", selection: $level, options: Level.allCases.filter { l in shelf.contains { $0.level == l } }) { $0.label }
                    filterMenu("Matériel", selection: $equipment, options: Equipment.allCases.filter { e in shelf.contains { $0.equipment == e } }) { $0.label }
                    if hasFilter {
                        Button("Effacer les filtres") { muscle = nil; level = nil; equipment = nil }
                            .font(.subheadline)
                            .buttonStyle(.plain)
                            .foregroundStyle(.fonte)
                            .padding(.horizontal, 6)
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))

            if filtered.isEmpty {
                Text(archivedMode && shelf.isEmpty ? "Aucun exercice archivé." : "Aucun exercice ne correspond.")
                    .foregroundStyle(.secondary)
            }
            Section {
                ForEach(filtered) { exercise in
                    if let onPick {
                        Button { onPick(exercise) } label: { ExerciseRow(exercise: exercise) }
                            .tint(.primary)
                    } else {
                        NavigationLink { ExerciseDetailView(exercise: exercise) } label: { ExerciseRow(exercise: exercise) }
                            .swipeActions { shelfActions(for: exercise) }
                    }
                }
            } footer: {
                if onPick == nil && !filtered.isEmpty {
                    Text(archivedMode
                         ? "Balaye un exercice vers la gauche pour le restaurer. Son historique est gardé."
                         : "Balaye un exercice vers la gauche pour l'archiver : il n'est plus proposé, son historique reste. Un exercice à toi jamais fait peut aussi être supprimé.")
                }
            }
        }
        .searchable(text: $search, prompt: "Rechercher un exercice")
        .navigationTitle("Exercices")
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button { creating = true } label: { Label("Nouvel exercice", systemImage: "plus") } }
        }
        .sheet(isPresented: $creating) { NavigationStack { ExerciseEditor(exercise: nil) } }
        .confirmationDialog("Supprimer cet exercice ?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { exercise in
            Button("Supprimer \(exercise.name)", role: .destructive) { delete(exercise) }
        } message: { _ in
            Text("Il disparaît aussi des séances types où il est. Tu ne l'as jamais fait : aucun historique n'est perdu.")
        }
    }

    /// Archiver ou restaurer ; supprimer seulement un exercice à soi qui n'a jamais servi (sinon l'historique le garde).
    @ViewBuilder
    private func shelfActions(for exercise: Exercise) -> some View {
        if exercise.isArchived {
            Button { setArchived(exercise, false) } label: { Label("Restaurer", systemImage: "arrow.uturn.left") }
                .tint(.fonte)
        } else {
            if exercise.isCustom, let id = exercise.id, !data.value.used.contains(id) {
                Button(role: .destructive) { deleting = exercise } label: { Label("Supprimer", systemImage: "trash") }
            }
            Button { setArchived(exercise, true) } label: { Label("Archiver", systemImage: "archivebox") }
                .tint(.gray)
        }
    }

    private func setArchived(_ exercise: Exercise, _ archived: Bool) {
        var updated = exercise
        updated.isArchived = archived
        attempt { try WorkoutService().save(updated) }
    }

    private func delete(_ exercise: Exercise) {
        attempt { _ = try AppDatabase.shared.writer.write { db in try exercise.delete(db) } }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.subheadline)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(selected ? Color.fonte : Color.secondary.opacity(0.15), in: .capsule)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .buttonStyle(.plain)
    }

    /// Un filtre en menu : « Niveau », puis la valeur choisie.
    private func filterMenu<Value: Hashable & Identifiable>(_ title: String, selection: Binding<Value?>, options: [Value],
                                                          label: @escaping (Value) -> String) -> some View {
        let selected = selection.wrappedValue != nil
        return Menu {
            Picker(title, selection: selection) {
                Text("Tous").tag(Value?.none)
                ForEach(options) { option in Text(label(option)).tag(Value?.some(option)) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(selection.wrappedValue.map(label) ?? title)
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
            }
            .font(.subheadline)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(selected ? Color.fonte : Color.secondary.opacity(0.15), in: .capsule)
            .foregroundStyle(selected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

struct ExerciseRow: View {
    let exercise: Exercise

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: exercise.imageURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: exercise.equipment.symbol).foregroundStyle(.secondary)
            }
            .frame(width: 48, height: 48)
            .background(.quaternary)
            .clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise.name)
                Text("\(exercise.muscle.label) · \(exercise.equipment.label) · \(exercise.level.label)").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Créer ou modifier un exercice : mêmes champs que la fiche du site (niveau, consignes, photo, archivé).
struct ExerciseEditor: View {
    @Environment(\.dismiss) private var dismiss
    let exercise: Exercise?

    @State private var name = ""
    @State private var muscle: Muscle = .pectoraux
    @State private var equipment: Equipment = .barre
    @State private var kind: ExerciseKind = .weight
    @State private var level: Level = .debutant
    @State private var repMin = 8
    @State private var repMax = 12
    @State private var rest = 120
    @State private var increment = 2.5
    @State private var notes = ""
    @State private var howto = ""
    @State private var imageKey = ""
    @State private var isArchived = false

    var body: some View {
        Form {
            Section {
                TextField("Nom", text: $name)
                Picker("Muscle", selection: $muscle) { ForEach(Muscle.allCases) { Text($0.label).tag($0) } }
                Picker("Matériel", selection: $equipment) { ForEach(Equipment.allCases) { Text($0.label).tag($0) } }
                Picker("Mesure", selection: $kind) { ForEach(ExerciseKind.allCases) { Text($0.label).tag($0) } }
                Picker("Niveau", selection: $level) { ForEach(Level.allCases) { Text($0.label).tag($0) } }
            }
            Section("Par défaut") {
                Stepper("Reps mini : \(repMin)", value: $repMin, in: 1...100)
                Stepper("Reps maxi : \(repMax)", value: $repMax, in: repMin...100)
                Stepper("Repos : \(Format.clock(rest))", value: $rest, in: 0...600, step: 15)
                Stepper("Palier : \(Format.kg(increment))", value: $increment, in: 0...20, step: 0.5)
            }
            Section {
                TextField("Comment faire : les 2 ou 3 points clés de la technique", text: $howto, axis: .vertical)
                    .lineLimit(2...8)
            } header: {
                Text("Consignes")
            }
            Section {
                TextField("Barbell_Squat", text: $imageKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if let url = Exercise.imageURL(key: imageKey) {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFit()
                        } else if phase.error != nil {
                            Text("Pas de photo pour cet identifiant.").font(.footnote).foregroundStyle(.secondary)
                        } else {
                            ProgressView()
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 120)
                }
            } header: {
                Text("Photo")
            } footer: {
                Text("Identifiant d'un exercice de la base libre free-exercise-db, par exemple Barbell_Squat. Le même que sur le site.")
            }
            Section {
                TextField("Note épinglée (réglage du siège, prise…)", text: $notes, axis: .vertical)
            } footer: {
                Text("Elle s'affiche à chaque fois que tu fais l'exercice.")
            }
            if exercise != nil {
                Section {
                    Toggle("Archivé", isOn: $isArchived)
                } footer: {
                    Text("Archivé, il n'est plus proposé dans les séances et les séances types. Son historique reste.")
                }
            }
        }
        .navigationTitle(exercise == nil ? "Nouvel exercice" : "Modifier")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Enregistrer") { save() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            guard let exercise else { return }
            name = exercise.name; muscle = exercise.muscle; equipment = exercise.equipment; kind = exercise.kind; level = exercise.level
            repMin = exercise.repMin; repMax = exercise.repMax; rest = exercise.restSeconds; increment = exercise.incrementKg
            notes = exercise.notes ?? ""; howto = exercise.howto ?? ""; imageKey = exercise.imageKey ?? ""
            isArchived = exercise.isArchived
        }
    }

    /// Un texte vidé reste une chaîne vide s'il y avait quelque chose : le site garde l'ancienne valeur quand il reçoit null.
    private func cleared(_ text: String, before: String?) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty && (before ?? "").isEmpty ? nil : trimmed
    }

    private func save() {
        var target = exercise ?? Exercise(name: name, muscle: muscle, equipment: equipment, kind: kind, restSeconds: rest,
                                          repMin: repMin, repMax: repMax, incrementKg: increment)
        target.name = name.trimmingCharacters(in: .whitespaces)
        target.muscle = muscle; target.equipment = equipment; target.kind = kind; target.level = level
        target.repMin = repMin; target.repMax = max(repMin, repMax); target.restSeconds = rest; target.incrementKg = increment
        target.notes = notes.isEmpty ? nil : notes
        target.howto = cleared(howto, before: exercise?.howto)
        target.imageKey = cleared(imageKey, before: exercise?.imageKey)
        target.isArchived = exercise == nil ? false : isArchived
        attempt { try WorkoutService().save(target) }
        dismiss()
    }
}
