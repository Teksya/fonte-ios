import SwiftUI
import FonteKit

/// Un exercice de la séance : la note épinglée, la charge proposée, les séries avec la colonne « Précédent ».
struct EntrySection: View {
    let entry: EntryDetail
    var onCheck: (WorkoutSet) -> Void
    var onReplace: () -> Void

    @State private var showDetail = false
    @State private var showPlates = false

    private var service: WorkoutService { WorkoutService() }

    var body: some View {
        let columns = entry.kind.columns
        let working = entry.workingSets

        Section {
            if let note = entry.exercise.notes, !note.isEmpty {
                Label(note, systemImage: "pin.fill").font(.footnote).foregroundStyle(.orange)
            }
            if let suggestion = entry.suggestion {
                Label(suggestion.text, systemImage: "arrow.up.right.circle").font(.footnote).foregroundStyle(.secondary)
            }
            HStack {
                Text("Série").frame(width: 40, alignment: .leading)
                Text("Précédent").frame(maxWidth: .infinity, alignment: .leading)
                if let weight = columns.weight { Text(weight).frame(width: 70) }
                Text(columns.reps).frame(width: 56)
                Image(systemName: "checkmark").frame(width: 36)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)

            ForEach(entry.sets) { set in
                let workIndex = working.firstIndex { $0.id == set.id }
                let before = workIndex.flatMap { entry.previous[safe: $0] }
                SetRow(set: set, kind: entry.kind, number: workIndex.map { $0 + 1 },
                       previous: before.map { Format.set(kind: entry.kind, weight: $0.weight, reps: $0.reps) },
                       onCheck: {
                           if let updated = try? service.toggle(set) { onCheck(updated) }
                       })
                .swipeActions { Button("Supprimer", role: .destructive) { attempt { try service.delete(set) } } }
            }
            Button { attempt { try service.addSet(to: entry.entry.id!) } } label: { Label("Ajouter une série", systemImage: "plus") }
                .font(.subheadline)
        } header: {
            HStack {
                Button { showDetail = true } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            if let letter = entry.entry.superset {
                                Text(letter).font(.caption.bold()).padding(.horizontal, 6).background(.orange, in: .capsule).foregroundStyle(.white)
                            }
                            Text(entry.exercise.name).font(.headline).foregroundStyle(.orange)
                        }
                        Text("\(entry.entry.repMin)–\(entry.entry.repMax) \(columns.reps) · repos \(Format.clock(entry.entry.restSeconds))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .textCase(nil)
                Spacer()
                Menu {
                    if entry.kind == .weight {
                        Button { attempt { try service.addWarmups(to: entry.entry.id!) } } label: { Label("Échauffement automatique", systemImage: "flame") }
                        Button { showPlates = true } label: { Label("Disques à charger", systemImage: "circle.grid.2x1") }
                    }
                    Button { onReplace() } label: { Label("Remplacer l'exercice", systemImage: "arrow.triangle.2.circlepath") }
                    Menu("Repos") {
                        ForEach([0, 30, 60, 90, 120, 150, 180, 240, 300], id: \.self) { seconds in
                            Button(seconds == 0 ? "Sans repos" : Format.clock(seconds)) {
                                var updated = entry.entry
                                updated.restSeconds = seconds
                                attempt { try service.update(updated) }
                            }
                        }
                    }
                    Button(role: .destructive) { attempt { try service.remove(entry.entry) } } label: { Label("Retirer de la séance", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3)
                }
            }
        }
        .sheet(isPresented: $showDetail) { NavigationStack { ExerciseDetailView(exercise: entry.exercise) } }
        .sheet(isPresented: $showPlates) {
            PlatesSheet(target: entry.sets.first { !$0.isDone && $0.type.isWorking }?.weight ?? entry.sets.last?.weight ?? 60)
                .presentationDetents([.medium])
        }
    }
}

/// Une série : type (menu), précédent, charge, reps, coche.
struct SetRow: View {
    let set: WorkoutSet
    let kind: ExerciseKind
    let number: Int?
    let previous: String?
    var onCheck: () -> Void

    private func edit(_ change: (inout WorkoutSet) -> Void) {
        var updated = set
        change(&updated)
        attempt { try WorkoutService().save(updated) }
    }

    var body: some View {
        HStack {
            Menu {
                Picker("Type", selection: Binding(get: { set.type }, set: { value in edit { $0.type = value } })) {
                    ForEach(SetType.allCases) { Text($0.label).tag($0) }
                }
                Menu("RPE") {
                    Button("Aucun") { edit { $0.rpe = nil } }
                    ForEach(RPE.values, id: \.self) { value in Button(RPE.label(value)) { edit { $0.rpe = value } } }
                }
            } label: {
                Text(set.type.badge ?? number.map(String.init) ?? "–")
                    .font(.subheadline.bold())
                    .foregroundStyle(set.type == .normal ? Color.primary : Color.orange)
                    .frame(width: 40, alignment: .leading)
            }
            Text(previous ?? "—").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            if kind.columns.weight != nil {
                TextField("0", value: Binding(get: { set.weight }, set: { value in edit { $0.weight = value } }), format: .number)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.center)
                    .frame(width: 70)
                    .padding(.vertical, 4)
                    .background(.quaternary, in: .rect(cornerRadius: 6))
            }
            TextField("0", value: Binding(get: { set.reps }, set: { value in edit { $0.reps = value } }), format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .frame(width: 56)
                .padding(.vertical, 4)
                .background(.quaternary, in: .rect(cornerRadius: 6))
            Button(action: onCheck) {
                Image(systemName: set.isDone ? "checkmark.square.fill" : "square")
                    .font(.title2)
                    .foregroundStyle(set.isDone ? Color.green : Color.secondary)
            }
            .buttonStyle(.plain)
            .frame(width: 36)
            .sensoryFeedback(.impact(weight: .medium), trigger: set.isDone)
        }
        .listRowBackground(set.isDone ? Color.green.opacity(0.12) : nil)
        .overlay(alignment: .bottomLeading) {
            HStack(spacing: 6) {
                if let rpe = set.rpe { Text("@\(Format.number(rpe))") }
                if let bpm = set.heartRate { Text("\(Int(bpm)) bpm").foregroundStyle(.pink) }
            }
            .font(.caption2).foregroundStyle(.secondary).offset(x: 22, y: 6)
        }
    }
}

/// Le calculateur de disques : ce qu'on charge de chaque côté de la barre.
struct PlatesSheet: View {
    @State var target: Double
    @AppStorage("barWeight") private var bar: Double = 20

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("Charge : \(Format.kg(target))", value: $target, in: 0...500, step: 2.5)
                    Picker("Barre", selection: $bar) {
                        ForEach([20.0, 15, 10, 7.5], id: \.self) { Text(Format.kg($0)).tag($0) }
                    }
                }
                Section("De chaque côté") {
                    if let plates = Training.plates(total: target, bar: bar) {
                        HStack(alignment: .center, spacing: 4) {
                            Rectangle().fill(.gray).frame(width: 30, height: 8)
                            ForEach(Array(plates.enumerated()), id: \.offset) { _, plate in
                                RoundedRectangle(cornerRadius: 3).fill(.orange.gradient).frame(width: 12, height: 30 + plate * 3)
                            }
                        }
                        Text(Format.plates(plates)).font(.title3.bold())
                    } else {
                        Text(target <= bar ? "Barre à vide." : "Impossible avec les disques standard.").foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Disques")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
