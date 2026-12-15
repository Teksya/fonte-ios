import SwiftUI
import FonteKit

/// Un exercice de la séance : la note épinglée, la charge proposée, les séries avec la colonne « Précédent ».
struct EntrySection: View {
    let entry: EntryDetail
    var onCheck: (WorkoutSet) -> Void
    var onReplace: () -> Void

    @State private var showDetail = false
    @State private var showPlates = false
    @ScaledMetric(relativeTo: .subheadline) private var numberWidth = SetGrid.number
    @ScaledMetric(relativeTo: .subheadline) private var weightWidth = SetGrid.weight
    @ScaledMetric(relativeTo: .subheadline) private var repsWidth = SetGrid.reps
    @ScaledMetric(relativeTo: .subheadline) private var checkWidth = SetGrid.check

    private var service: WorkoutService { WorkoutService() }

    var body: some View {
        let columns = entry.kind.columns
        let working = entry.workingSets

        Section {
            if let note = entry.exercise.notes, !note.isEmpty {
                Label(note, systemImage: "pin.fill").font(.footnote).foregroundStyle(.fonte)
            }
            if let suggestion = entry.suggestion {
                Label(suggestion.text, systemImage: "arrow.up.right.circle").font(.footnote).foregroundStyle(.secondary)
            }
            HStack(spacing: SetGrid.spacing) {
                Text("Série").frame(width: numberWidth, alignment: .leading)
                Text("Précédent").frame(maxWidth: .infinity, alignment: .leading)
                if let weight = columns.weight { Text(weight).frame(width: weightWidth) }
                Text(columns.reps).frame(width: repsWidth)
                Image(systemName: "checkmark").frame(width: checkWidth)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)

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
            Button { attempt { try service.addSet(to: entry.entry.id!) } } label: { Label("Ajouter une série", systemImage: "plus.circle") }
                .font(.subheadline.weight(.medium))
        } header: {
            HStack {
                Button { showDetail = true } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            if let letter = entry.entry.superset {
                                Text(letter).font(.caption.bold()).padding(.horizontal, 6).background(.fonte, in: .capsule).foregroundStyle(.white)
                            }
                            Text(entry.exercise.name).font(.title3.bold()).foregroundStyle(.primary).multilineTextAlignment(.leading)
                        }
                        Text("\(entry.entry.repMin)–\(entry.entry.repMax) \(columns.reps) · repos \(Format.clock(entry.entry.restSeconds))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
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
                    Image(systemName: "ellipsis.circle").font(.title2).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                }
            }
            .textCase(nil)
        }
        .sheet(isPresented: $showDetail) { NavigationStack { ExerciseDetailView(exercise: entry.exercise) } }
        .sheet(isPresented: $showPlates) {
            NavigationStack {
                PlatesSheet(target: entry.sets.first { !$0.isDone && $0.type.isWorking }?.weight ?? entry.sets.last?.weight ?? 60)
            }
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

    @ScaledMetric(relativeTo: .subheadline) private var numberWidth = SetGrid.number
    @ScaledMetric(relativeTo: .subheadline) private var weightWidth = SetGrid.weight
    @ScaledMetric(relativeTo: .subheadline) private var repsWidth = SetGrid.reps
    @ScaledMetric(relativeTo: .subheadline) private var checkWidth = SetGrid.check

    private func edit(_ change: (inout WorkoutSet) -> Void) {
        var updated = set
        change(&updated)
        attempt { try WorkoutService().save(updated) }
    }

    var body: some View {
        HStack(spacing: SetGrid.spacing) {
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
                    .frame(width: numberWidth, alignment: .leading)
            }
            // La dernière fois, puis le RPE et la fréquence cardiaque de cette série.
            VStack(alignment: .leading, spacing: 1) {
                Text(previous ?? "—").font(.subheadline).foregroundStyle(.secondary)
                if set.rpe != nil || set.heartRate != nil {
                    HStack(spacing: 6) {
                        if let rpe = set.rpe { Text("@\(Format.number(rpe))").foregroundStyle(.secondary) }
                        if let bpm = set.heartRate { Text("\(Int(bpm)) bpm").foregroundStyle(.pink) }
                    }
                    .font(.caption2)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: .leading)
            if kind.columns.weight != nil {
                TextField("0", value: Binding(get: { set.weight }, set: { value in edit { $0.weight = value } }), format: .number)
                    .keyboardType(.decimalPad)
                    .modifier(SetField())
                    .frame(width: weightWidth)
            }
            TextField("0", value: Binding(get: { set.reps }, set: { value in edit { $0.reps = value } }), format: .number)
                .keyboardType(.numberPad)
                .modifier(SetField())
                .frame(width: repsWidth)
            Button(action: onCheck) {
                Image(systemName: set.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(set.isDone ? Color.green : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: checkWidth, height: checkWidth)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.impact(weight: .medium), trigger: set.isDone)
        }
        .listRowBackground(set.isDone ? Color.green.opacity(0.14) : nil)
    }

}

/// Une case de saisie (charge, reps) : chiffres centrés sur un fond arrondi.
private struct SetField: ViewModifier {
    func body(content: Content) -> some View {
        content
            .multilineTextAlignment(.center)
            .font(.body.weight(.semibold))
            .monospacedDigit()
            .padding(.vertical, 6)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Les largeurs des colonnes d'une série, à la taille de texte par défaut (elles grandissent avec Dynamic Type).
enum SetGrid {
    static let spacing: CGFloat = 8
    static let number: CGFloat = 32
    static let weight: CGFloat = 68
    static let reps: CGFloat = 52
    static let check: CGFloat = 36
}

/// Le calculateur de disques : ce qu'on charge de chaque côté de la barre (feuille de la séance, ou Plus › Disques).
struct PlatesSheet: View {
    @State var target: Double
    @AppStorage("barWeight") private var bar: Double = 20

    var body: some View {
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
                            RoundedRectangle(cornerRadius: 3).fill(.fonte.gradient).frame(width: 12, height: 30 + plate * 3)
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
