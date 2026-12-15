import SwiftUI
import SwiftData
import FonteKit

/// Créer ou modifier une séance type : ses exercices, séries, fourchette de reps et repos.
struct RoutineEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Routine> { !$0.isArchived }) private var routines: [Routine]
    let routine: Routine?

    @State private var draft: Routine?
    @State private var picking = false
    @State private var confirmArchive = false

    var body: some View {
        Group {
            if let draft { form(draft) } else { ProgressView() }
        }
        .onAppear {
            guard draft == nil else { return }
            if let routine { draft = routine } else {
                let new = Routine(name: "Nouvelle séance", sort: (routines.map(\.sort).max() ?? -1) + 1)
                context.insert(new)
                draft = new
            }
        }
    }

    private func form(_ routine: Routine) -> some View {
        @Bindable var routine = routine
        return Form {
            Section { TextField("Nom", text: $routine.name) }
            Section("Exercices") {
                ForEach(routine.orderedItems) { item in
                    RoutineItemRow(item: item)
                }
                .onDelete { offsets in
                    let items = routine.orderedItems
                    for index in offsets { context.delete(items[index]) }
                }
                .onMove { source, destination in
                    var items = routine.orderedItems
                    items.move(fromOffsets: source, toOffset: destination)
                    for (sort, item) in items.enumerated() { item.sort = sort }
                }
                Button { picking = true } label: { Label("Ajouter un exercice", systemImage: "plus") }
            }
            if self.routine != nil {
                Section {
                    Button("Archiver cette séance type", role: .destructive) { confirmArchive = true }
                } footer: {
                    Text("Elle sort de la rotation. Les séances déjà faites restent dans l'historique.")
                }
            }
        }
        .navigationTitle(routine.name)
        .toolbar { EditButton() }
        .sheet(isPresented: $picking) {
            ExercisePicker { exercise in
                let item = RoutineItem(exercise: exercise, sort: (routine.items.map(\.sort).max() ?? -1) + 1, sets: 3)
                item.routine = routine
                context.insert(item)
            }
        }
        .confirmationDialog("Archiver \(routine.name) ?", isPresented: $confirmArchive, titleVisibility: .visible) {
            Button("Archiver", role: .destructive) {
                routine.isArchived = true
                try? context.save()
                dismiss()
            }
        }
        .onDisappear { try? context.save() }
    }
}

private struct RoutineItemRow: View {
    @Bindable var item: RoutineItem

    var body: some View {
        let exercise = item.exercise
        VStack(alignment: .leading, spacing: 6) {
            Text(exercise?.name ?? "?").font(.headline)
            Stepper("\(item.sets) série\(item.sets > 1 ? "s" : "")", value: $item.sets, in: 1...10)
            Stepper("\(item.repMin ?? exercise?.repMin ?? 8)–\(item.repMax ?? exercise?.repMax ?? 12) reps",
                    onIncrement: { shift(1) }, onDecrement: { shift(-1) })
            Stepper("Repos \(Format.clock(item.restSeconds ?? exercise?.restSeconds ?? 120))",
                    value: Binding(get: { item.restSeconds ?? exercise?.restSeconds ?? 120 }, set: { item.restSeconds = $0 }),
                    in: 0...600, step: 15)
            Picker("Superset", selection: Binding(get: { item.superset ?? "" }, set: { item.superset = $0.isEmpty ? nil : $0 })) {
                Text("Aucun").tag("")
                ForEach(["A", "B", "C", "D"], id: \.self) { Text($0).tag($0) }
            }
        }
        .font(.subheadline)
    }

    /// Décale la fourchette de reps (8–12 → 9–13).
    private func shift(_ delta: Int) {
        let min = (item.repMin ?? item.exercise?.repMin ?? 8) + delta
        let max = (item.repMax ?? item.exercise?.repMax ?? 12) + delta
        guard min >= 1 else { return }
        item.repMin = min
        item.repMax = max
    }
}
