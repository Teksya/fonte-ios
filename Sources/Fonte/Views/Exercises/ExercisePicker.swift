import SwiftUI
import SwiftData
import FonteKit

/// Choisir un exercice : recherche, filtre par muscle, création d'un exercice à soi.
struct ExercisePicker: View {
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Exercise> { !$0.isArchived }, sort: \Exercise.name) private var exercises: [Exercise]
    var onPick: (Exercise) -> Void

    @State private var search = ""
    @State private var muscle: Muscle?
    @State private var creating = false

    private var filtered: [Exercise] {
        exercises.filter { exercise in
            (muscle == nil || exercise.muscle == muscle)
                && (search.isEmpty || exercise.name.localizedStandardContains(search))
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        chip("Tous", selected: muscle == nil) { muscle = nil }
                        ForEach(Muscle.allCases.filter { m in exercises.contains { $0.muscle == m } }) { m in
                            chip(m.label, selected: muscle == m) { muscle = m }
                        }
                    }
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                ForEach(filtered) { exercise in
                    Button {
                        onPick(exercise)
                        dismiss()
                    } label: {
                        ExerciseRow(exercise: exercise)
                    }
                    .tint(.primary)
                }
            }
            .searchable(text: $search, prompt: "Rechercher un exercice")
            .navigationTitle("Exercices")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button { creating = true } label: { Image(systemName: "plus") } }
            }
            .sheet(isPresented: $creating) {
                NavigationStack { ExerciseEditor(exercise: nil) }
            }
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.subheadline)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(selected ? Color.orange : Color.secondary.opacity(0.15), in: .capsule)
            .foregroundStyle(selected ? .white : .primary)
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
                Text(exercise.name).font(.body)
                Text("\(exercise.muscle.label) · \(exercise.equipment.label)").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Créer ou modifier un exercice.
struct ExerciseEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let exercise: Exercise?

    @State private var name = ""
    @State private var muscle: Muscle = .pectoraux
    @State private var equipment: Equipment = .barre
    @State private var kind: ExerciseKind = .weight
    @State private var repMin = 8
    @State private var repMax = 12
    @State private var rest = 120
    @State private var increment = 2.5
    @State private var notes = ""

    var body: some View {
        Form {
            Section {
                TextField("Nom", text: $name)
                Picker("Muscle", selection: $muscle) { ForEach(Muscle.allCases) { Text($0.label).tag($0) } }
                Picker("Matériel", selection: $equipment) { ForEach(Equipment.allCases) { Text($0.label).tag($0) } }
                Picker("Mesure", selection: $kind) { ForEach(ExerciseKind.allCases) { Text($0.label).tag($0) } }
            }
            Section("Par défaut") {
                Stepper("Reps mini : \(repMin)", value: $repMin, in: 1...100)
                Stepper("Reps maxi : \(repMax)", value: $repMax, in: repMin...100)
                Stepper("Repos : \(Format.clock(rest))", value: $rest, in: 0...600, step: 15)
                Stepper("Palier : \(Format.kg(increment))", value: $increment, in: 0...20, step: 0.5)
            }
            Section {
                TextField("Note épinglée (réglage du siège, prise…)", text: $notes, axis: .vertical)
            } footer: {
                Text("Elle s'affiche à chaque fois que tu fais l'exercice.")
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
            name = exercise.name; muscle = exercise.muscle; equipment = exercise.equipment; kind = exercise.kind
            repMin = exercise.repMin; repMax = exercise.repMax; rest = exercise.restSeconds; increment = exercise.incrementKg
            notes = exercise.notes ?? ""
        }
    }

    private func save() {
        let target = exercise ?? {
            let new = Exercise(name: name, muscle: muscle, equipment: equipment, kind: kind, restSeconds: rest,
                               repMin: repMin, repMax: repMax, incrementKg: increment, isCustom: true)
            context.insert(new)
            return new
        }()
        target.name = name.trimmingCharacters(in: .whitespaces)
        target.muscle = muscle; target.equipment = equipment; target.kind = kind
        target.repMin = repMin; target.repMax = max(repMin, repMax); target.restSeconds = rest; target.incrementKg = increment
        target.notes = notes.isEmpty ? nil : notes
        try? context.save()
        dismiss()
    }
}
