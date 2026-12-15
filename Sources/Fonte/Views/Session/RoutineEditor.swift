import SwiftUI
import GRDB
import FonteKit

/// Créer ou modifier une séance type : ses exercices, séries, fourchette de reps, repos et supersets.
struct RoutineEditor: View {
    @Environment(\.dismiss) private var dismiss
    let routineId: Int64?

    @State private var id: Int64?
    @State private var detail: LiveQuery<RoutineDetail?>?
    @State private var name = ""
    @State private var picking = false
    @State private var confirmArchive = false
    @State private var editMode: EditMode = .inactive

    private var service: WorkoutService { WorkoutService() }

    var body: some View {
        Form {
            Section {
                TextField("Nom", text: $name).onSubmit(saveName)
            }
            if let current = detail?.value {
                Section("Exercices") {
                    ForEach(current.items, id: \.item.id) { pair in
                        RoutineItemRow(item: pair.item, exercise: pair.exercise)
                    }
                    .onDelete { offsets in
                        for index in offsets { attempt { try service.delete(current.items[index].item) } }
                    }
                    .onMove { source, destination in
                        var items = current.items.map(\.item)
                        items.move(fromOffsets: source, toOffset: destination)
                        attempt { try service.reorder(items) }
                    }
                    Button { picking = true } label: { Label("Ajouter un exercice", systemImage: "plus") }
                }
                if routineId != nil {
                    Section {
                        Button("Archiver cette séance type", role: .destructive) { confirmArchive = true }
                    } footer: {
                        Text("Elle sort de la rotation. Les séances déjà faites restent dans l'historique.")
                    }
                }
            }
        }
        .environment(\.editMode, $editMode)
        .navigationTitle(name.isEmpty ? "Séance type" : name)
        .toolbar { Button(editMode.isEditing ? "OK" : "Réordonner") { editMode = editMode.isEditing ? .inactive : .active } }
        .sheet(isPresented: $picking) {
            ExercisePicker { exercise in
                if let id, let exerciseId = exercise.id { attempt { try service.addItem(exerciseId: exerciseId, to: id) } }
            }
        }
        .confirmationDialog("Archiver \(name) ?", isPresented: $confirmArchive, titleVisibility: .visible) {
            Button("Archiver", role: .destructive) {
                if var routine = detail?.value?.routine {
                    routine.isArchived = true
                    attempt { try service.save(routine) }
                }
                dismiss()
            }
        }
        .onAppear(perform: load)
        .onDisappear(perform: saveName)
    }

    private func load() {
        guard detail == nil else { return }
        var current = routineId
        if current == nil {
            let sort = (try? AppDatabase.shared.writer.read { db in try Int.fetchOne(db, sql: "SELECT MAX(sort) FROM routine") }) ?? nil
            current = try? service.save(Routine(name: "Nouvelle séance", sort: (sort ?? -1) + 1)).id
        }
        guard let current else { return }
        id = current
        let query = LiveQuery<RoutineDetail?>(nil) { db in try Queries.routines(db).first { $0.routine.id == current } }
        detail = query
        name = query.value?.routine.name ?? "Nouvelle séance"
    }

    private func saveName() {
        guard var routine = detail?.value?.routine, routine.name != name, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        routine.name = name
        attempt { try service.save(routine) }
    }
}

private struct RoutineItemRow: View {
    let item: RoutineItem
    let exercise: Exercise

    private func edit(_ change: (inout RoutineItem) -> Void) {
        var updated = item
        change(&updated)
        attempt { try WorkoutService().save(updated) }
    }

    var body: some View {
        let repMin = item.repMin ?? exercise.repMin
        let repMax = item.repMax ?? exercise.repMax
        let rest = item.restSeconds ?? exercise.restSeconds
        VStack(alignment: .leading, spacing: 6) {
            Text(exercise.name).font(.headline)
            Stepper("\(item.sets) série\(item.sets > 1 ? "s" : "")",
                    onIncrement: { edit { $0.sets = min(10, $0.sets + 1) } }, onDecrement: { edit { $0.sets = max(1, $0.sets - 1) } })
            Stepper("\(repMin)–\(repMax) reps",
                    onIncrement: { edit { $0.repMin = repMin + 1; $0.repMax = repMax + 1 } },
                    onDecrement: { if repMin > 1 { edit { $0.repMin = repMin - 1; $0.repMax = repMax - 1 } } })
            Stepper("Repos \(Format.clock(rest))",
                    onIncrement: { edit { $0.restSeconds = min(600, rest + 15) } }, onDecrement: { edit { $0.restSeconds = max(0, rest - 15) } })
            Picker("Superset", selection: Binding(get: { item.superset ?? "" }, set: { value in edit { $0.superset = value.isEmpty ? nil : value } })) {
                Text("Aucun").tag("")
                ForEach(["A", "B", "C", "D"], id: \.self) { Text($0).tag($0) }
            }
        }
        .font(.subheadline)
    }
}
