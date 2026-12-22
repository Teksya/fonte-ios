import SwiftUI
import GRDB
import FonteKit

// Corriger une séance terminée (nom, date, durée, notes, séries), ou noter après coup une séance faite sans l'app.
// Comme l'historique du site : la fiche de la séance et l'éditeur de ses séries.

extension WorkoutService {
    /// Une séance passée : terminée tout de suite, avec les exercices d'une séance type si on en choisit une.
    func createPast(name: String, startedAt: Date, minutes: Int, routineId: Int64?) throws -> Int64 {
        try database.writer.write { db in
            var workout = Workout(name: name, routineId: routineId, startedAt: startedAt,
                                  endedAt: startedAt.addingTimeInterval(Double(max(minutes, 1)) * 60))
            try workout.insert(db)
            if let routineId {
                let items = try RoutineItem.filter(sql: "routineId = ?", arguments: [routineId]).order(sql: "sort").fetchAll(db)
                for (position, item) in items.enumerated() {
                    guard let exercise = try Exercise.fetchOne(db, key: item.exerciseId) else { continue }
                    try Self.addDone(exercise, to: workout, position: position, sets: item.sets,
                                     repMin: item.repMin, repMax: item.repMax, rest: item.restSeconds, db)
                }
            }
            return workout.id!
        }
    }

    /// Ajoute un exercice à une séance terminée, avec une série déjà faite.
    func addDone(exerciseId: Int64, to workoutId: Int64) throws {
        try database.writer.write { db in
            guard let exercise = try Exercise.fetchOne(db, key: exerciseId), let workout = try Workout.fetchOne(db, key: workoutId) else { return }
            let last = try Int.fetchOne(db, sql: "SELECT MAX(position) FROM workoutEntry WHERE workoutId = ?", arguments: [workoutId]) ?? -1
            try Self.addDone(exercise, to: workout, position: last + 1, sets: 1, db)
        }
    }

    /// Les séries sont cochées (faites), préremplies avec la dernière fois.
    private static func addDone(_ exercise: Exercise, to workout: Workout, position: Int, sets: Int,
                                repMin: Int? = nil, repMax: Int? = nil, rest: Int? = nil, _ db: Database) throws {
        var entry = WorkoutEntry(workoutId: workout.id!, exerciseId: exercise.id!, position: position, targetSets: max(1, sets),
                                 repMin: repMin ?? exercise.repMin, repMax: repMax ?? exercise.repMax, restSeconds: rest ?? exercise.restSeconds)
        try entry.insert(db)
        let previous = try Queries.previousSets(exerciseId: exercise.id!, before: workout, db).filter { $0.type.isWorking }
        for index in 0..<max(1, sets) {
            var set = WorkoutSet(entryId: entry.id!, position: index,
                                 weight: previous[safe: index]?.weight ?? previous.last?.weight,
                                 reps: previous[safe: index]?.reps ?? previous.last?.reps ?? entry.repMin,
                                 isDone: true, doneAt: workout.startedAt)
            try set.insert(db)
        }
    }

    /// Une série de plus dans un exercice d'une séance terminée (recopie la dernière).
    func addDoneSet(to entry: EntryDetail, at date: Date) throws {
        try database.writer.write { db in
            let last = entry.sets.last
            var set = WorkoutSet(entryId: entry.entry.id!, position: (last?.position ?? -1) + 1, weight: last?.weight, reps: last?.reps,
                                 isDone: true, doneAt: date)
            try set.insert(db)
        }
    }

    func save(_ workout: Workout) throws {
        try database.writer.write { db in try workout.update(db) }
    }
}

/// Noter une séance faite sans l'app.
struct PastWorkoutSheet: View {
    @Environment(\.dismiss) private var dismiss
    var created: (Int64) -> Void

    @State private var routines = LiveQuery<[RoutineDetail]>([]) { db in try Queries.routines(db) }
    @State private var name = "Séance"
    @State private var date = Date.now.addingTimeInterval(-3_600)
    @State private var minutes = 60
    @State private var routineId: Int64?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Séance type", selection: $routineId) {
                        Text("Aucune (je choisis les exercices)").tag(Int64?.none)
                        ForEach(routines.value) { Text($0.routine.name).tag($0.routine.id) }
                    }
                    TextField("Nom", text: $name)
                    DatePicker("Début", selection: $date, in: ...Date.now)
                    Stepper("Durée : \(minutes) min", value: $minutes, in: 5...300, step: 5)
                } footer: {
                    Text("Avec une séance type, ses exercices sont ajoutés, préremplis avec ta dernière fois. Tu corriges ensuite les charges et les répétitions.")
                }
            }
            .navigationTitle("Séance passée")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: routineId) { _, id in
                if let routine = routines.value.first(where: { $0.routine.id == id }) { name = routine.routine.name }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Créer") {
                        do {
                            let id = try WorkoutService().createPast(name: name.isEmpty ? "Séance" : name, startedAt: date, minutes: minutes, routineId: routineId)
                            dismiss()
                            created(id)
                        } catch {
                            FailureAlert.show(error.localizedDescription)
                        }
                    }
                }
            }
        }
    }
}

/// Modifier une séance terminée.
struct WorkoutEditView: View {
    @Environment(\.dismiss) private var dismiss
    let workoutId: Int64
    @State private var data: LiveQuery<WorkoutDetail?>
    @State private var name = ""
    @State private var start = Date.now
    @State private var minutes = 60
    @State private var notes = ""
    @State private var loaded = false
    @State private var picking = false
    @State private var removing: EntryDetail?

    private var service: WorkoutService { WorkoutService() }

    init(workoutId: Int64) {
        self.workoutId = workoutId
        _data = State(initialValue: LiveQuery(nil) { db in
            guard let workout = try Workout.fetchOne(db, key: workoutId) else { return nil }
            return try Queries.detail(of: workout, db, withHints: false)
        })
    }

    var body: some View {
        Form {
            if let detail = data.value {
                Section {
                    TextField("Nom", text: $name)
                    DatePicker("Début", selection: $start, in: ...Date.now)
                    Stepper("Durée : \(minutes) min", value: $minutes, in: 1...600, step: 5)
                    TextField("Notes", text: $notes, axis: .vertical)
                }
                ForEach(detail.entries) { entry in
                    Section {
                        ForEach(entry.sets) { set in
                            SetEditRow(set: set, kind: entry.kind)
                        }
                        .onDelete { offsets in
                            for index in offsets { attempt { try service.delete(entry.sets[index]) } }
                        }
                        Button { attempt { try service.addDoneSet(to: entry, at: start) } } label: {
                            Label("Ajouter une série", systemImage: "plus")
                        }
                        .font(.subheadline)
                    } header: {
                        HStack {
                            Text(entry.exercise.name)
                            Spacer()
                            Button(role: .destructive) { removing = entry } label: {
                                Image(systemName: "trash").frame(minWidth: 44, minHeight: 32).contentShape(.rect)
                            }
                            .accessibilityLabel("Retirer \(entry.exercise.name)")
                        }
                    }
                }
                Section {
                    Button { picking = true } label: { Label("Ajouter un exercice", systemImage: "plus.circle") }
                }
            } else {
                ContentUnavailableView("Séance introuvable", systemImage: "questionmark")
            }
        }
        .navigationTitle("Modifier la séance")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("OK") { saveInfo(); dismiss() }
            }
        }
        .confirmationDialog("Retirer \(removing?.exercise.name ?? "") ?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { entry in
            Button("Retirer de la séance", role: .destructive) { attempt { try service.remove(entry.entry) } }
        } message: { _ in
            Text("Ses séries déjà faites seront perdues.")
        }
        .sheet(isPresented: $picking) {
            ExercisePicker { exercise in attempt { try service.addDone(exerciseId: exercise.id!, to: workoutId) } }
        }
        .onChange(of: data.value?.workout.id, initial: true) { _, _ in fill() }
        .onDisappear { saveInfo() }
    }

    private func fill() {
        guard !loaded, let workout = data.value?.workout else { return }
        loaded = true
        name = workout.name
        start = workout.startedAt
        minutes = max(1, Int((workout.duration / 60).rounded()))
        notes = workout.notes ?? ""
    }

    private func saveInfo() {
        guard loaded, var workout = data.value?.workout else { return }
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let newName = name.trimmingCharacters(in: .whitespaces).isEmpty ? workout.name : name.trimmingCharacters(in: .whitespaces)
        let newEnd = start.addingTimeInterval(Double(minutes) * 60)
        guard workout.name != newName || workout.startedAt != start || workout.endedAt != newEnd || (workout.notes ?? "") != trimmed else { return }
        workout.name = newName
        workout.startedAt = start
        workout.endedAt = newEnd
        workout.notes = trimmed.isEmpty ? nil : trimmed
        attempt { try service.save(workout) }
    }
}

/// Une série d'une séance terminée : charge, répétitions, type. Enregistrée à chaque changement.
private struct SetEditRow: View {
    let set: WorkoutSet
    let kind: ExerciseKind
    @State private var weight: Double?
    @State private var reps: Int?
    @State private var loaded = false

    var body: some View {
        let columns = kind.columns
        HStack(spacing: 10) {
            Menu {
                Picker("Type", selection: Binding(get: { set.type }, set: { value in update { $0.type = value } })) {
                    ForEach(SetType.allCases) { Text($0.label).tag($0) }
                }
            } label: {
                Text(set.type.badge ?? "\(set.position + 1)")
                    .foregroundStyle(set.type == .normal ? Color.secondary : Color.orange)
                    .frame(width: 28, alignment: .leading)
            }
            if let unit = columns.weight {
                TextField("0", value: $weight, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                Text(unit).foregroundStyle(.secondary)
            }
            TextField("0", value: $reps, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing)
            Text(columns.reps).foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .onAppear {
            guard !loaded else { return }
            loaded = true
            weight = set.weight
            reps = set.reps
        }
        .onChange(of: weight) { _, value in if loaded, value != set.weight { update { $0.weight = value } } }
        .onChange(of: reps) { _, value in if loaded, value != set.reps { update { $0.reps = value } } }
    }

    private func update(_ change: (inout WorkoutSet) -> Void) {
        var copy = set
        change(&copy)
        attempt { try WorkoutService().save(copy) }
    }
}
