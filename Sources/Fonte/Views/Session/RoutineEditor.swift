import SwiftUI
import GRDB
import FonteKit

/// Créer ou modifier une séance type : nom, notes, place dans la rotation, puis ses exercices
/// (séries, reps mini et maxi, repos, supersets). Mêmes champs que la séance type du site.
struct RoutineEditor: View {
    @Environment(\.dismiss) private var dismiss
    let routineId: Int64?

    @State private var id: Int64?
    /// La séance type, et l'ordre de la rotation (ids des séances types actives).
    @State private var data: LiveQuery<(detail: RoutineDetail?, order: [Int64])>?
    @State private var name = ""
    @State private var notes = ""
    @State private var picking = false
    @State private var confirmArchive = false
    @State private var editMode: EditMode = .inactive

    private var service: WorkoutService { WorkoutService() }

    var body: some View {
        Form {
            Section {
                TextField("Nom", text: $name).onSubmit(saveHeader)
                TextField("Notes (objectif, consignes…)", text: $notes, axis: .vertical)
                    .lineLimit(1...6)
            }
            if let current = data?.value.detail {
                if let order = data?.value.order, let currentId = current.routine.id, let index = order.firstIndex(of: currentId), order.count > 1 {
                    Section {
                        Stepper("Place dans la rotation : \(index + 1) sur \(order.count)",
                                onIncrement: { move(order, from: index, by: 1) },
                                onDecrement: { move(order, from: index, by: -1) })
                    } footer: {
                        Text("Les séances types tournent dans cet ordre : après celle-ci vient la suivante.")
                    }
                }
                Section {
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
                } header: {
                    Text("Exercices")
                } footer: {
                    Text("Sans réglage, la fourchette de reps et le repos sont ceux de l'exercice. Même lettre de superset : enchaînés sans repos.")
                }
                if routineId != nil {
                    Section {
                        Button("Archiver cette séance type", role: .destructive) { confirmArchive = true }
                    } footer: {
                        Text("Elle sort de la rotation. Les séances déjà faites restent dans l'historique. Tu peux la restaurer depuis Séance › Séances types archivées.")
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
                saveHeader()
                if let id { attempt { try service.archive(routineId: id) } }
                dismiss()
            }
        }
        .onAppear(perform: load)
        .onDisappear(perform: saveHeader)
    }

    private func load() {
        guard data == nil else { return }
        var current = routineId
        if current == nil {
            let sort = (try? AppDatabase.shared.writer.read { db in try Int.fetchOne(db, sql: "SELECT MAX(sort) FROM routine WHERE isArchived = 0") }) ?? nil
            current = try? service.save(Routine(name: "Nouvelle séance", sort: (sort ?? -1) + 1)).id
        }
        guard let current else { return }
        id = current
        let query = LiveQuery<(detail: RoutineDetail?, order: [Int64])>((nil, [])) { db in
            (try Queries.routines(db).first { $0.routine.id == current },
             try Int64.fetchAll(db, sql: "SELECT id FROM routine WHERE isArchived = 0 ORDER BY sort, id"))
        }
        data = query
        name = query.value.detail?.routine.name ?? "Nouvelle séance"
        notes = query.value.detail?.routine.notes ?? ""
    }

    /// Enregistre le nom et les notes, relus dans la base : la séance type a pu changer entre-temps (archivée, déplacée).
    private func saveHeader() {
        guard let id, var routine = try? AppDatabase.shared.writer.read({ db in try Routine.fetchOne(db, key: id) }) else { return }
        let newName = name.trimmingCharacters(in: .whitespaces)
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let newNotes: String? = trimmedNotes.isEmpty ? nil : trimmedNotes
        guard (!newName.isEmpty && newName != routine.name) || newNotes != routine.notes else { return }
        if !newName.isEmpty { routine.name = newName }
        routine.notes = newNotes
        attempt { try service.save(routine) }
    }

    /// Avance ou recule la séance type d'une place dans la rotation.
    private func move(_ order: [Int64], from index: Int, by offset: Int) {
        let target = index + offset
        guard order.indices.contains(target) else { return }
        var ids = order
        ids.swapAt(index, target)
        attempt { try service.reorder(routineIds: ids) }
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
        let repMax = max(item.repMax ?? exercise.repMax, repMin)
        let rest = item.restSeconds ?? exercise.restSeconds
        let unit = exercise.kind.columns.reps
        // Les durées se règlent par 5 s.
        let step = exercise.kind == .time ? 5 : 1
        VStack(alignment: .leading, spacing: 6) {
            Text(exercise.name).font(.headline)
            Stepper("\(item.sets) série\(item.sets > 1 ? "s" : "")",
                    onIncrement: { edit { $0.sets = min(10, $0.sets + 1) } }, onDecrement: { edit { $0.sets = max(1, $0.sets - 1) } })
            // Mini et maxi se règlent chacun : le maxi ne descend pas sous le mini, le mini pousse le maxi.
            Stepper("Mini \(repMin) \(unit)",
                    onIncrement: { edit { $0.repMin = repMin + step; $0.repMax = max(repMax, repMin + step) } },
                    onDecrement: { if repMin > step { edit { $0.repMin = repMin - step; $0.repMax = repMax } } })
            Stepper("Maxi \(repMax) \(unit)",
                    onIncrement: { edit { $0.repMin = repMin; $0.repMax = repMax + step } },
                    onDecrement: { if repMax - step >= repMin { edit { $0.repMin = repMin; $0.repMax = repMax - step } } })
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

// MARK: - Rotation

extension WorkoutService {
    /// Range les séances types actives dans cet ordre (0, 1, 2…) : c'est l'ordre de la rotation, le `sort` du site.
    /// Seules celles dont la place change sont touchées (et repartent à la synchro).
    func reorder(routineIds ids: [Int64]) throws {
        try database.writer.write { db in
            for (sort, id) in ids.enumerated() {
                try db.execute(sql: "UPDATE routine SET sort = ? WHERE id = ? AND sort IS NOT ?", arguments: [sort, id, sort])
            }
        }
    }

    /// Sort une séance type de la rotation, sans rien supprimer.
    func archive(routineId: Int64) throws {
        try database.writer.write { db in
            try db.execute(sql: "UPDATE routine SET isArchived = 1 WHERE id = ?", arguments: [routineId])
        }
    }

    /// Remet une séance type archivée dans la rotation, à la fin.
    func restore(routineId: Int64) throws {
        try database.writer.write { db in
            let last = try Int.fetchOne(db, sql: "SELECT MAX(sort) FROM routine WHERE isArchived = 0") ?? -1
            try db.execute(sql: "UPDATE routine SET isArchived = 0, sort = ? WHERE id = ?", arguments: [last + 1, routineId])
        }
    }
}
