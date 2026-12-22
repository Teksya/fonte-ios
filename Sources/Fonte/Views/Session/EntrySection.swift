import SwiftUI
import GRDB
import FonteKit

/// Un exercice de la séance : la note épinglée, la charge proposée, les séries avec la colonne « Précédent ».
struct EntrySection: View {
    let entry: EntryDetail
    var onCheck: (WorkoutSet) -> Void
    var onReplace: () -> Void
    /// La case ouverte dans le pavé, tenue par la séance (un seul pavé pour tous les exercices).
    @Binding var keypad: KeypadTarget?

    @State private var showDetail = false
    @State private var showPlates = false
    @State private var dictation = VoiceDictation()
    @State private var voiceMessage: String?
    @State private var confirmRemove = false
    @State private var editingNote = false
    @State private var noteText = ""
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
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)

            ForEach(entry.sets) { set in
                let workIndex = working.firstIndex { $0.id == set.id }
                let before = workIndex.flatMap { entry.previous[safe: $0] }
                SetRow(set: set, kind: entry.kind, number: workIndex.map { $0 + 1 },
                       previous: before.map { Format.set(kind: entry.kind, weight: $0.weight, reps: $0.reps) },
                       onCheck: {
                           // Pas de reps notées : on ouvre le pavé dessus au lieu de cocher une série vide.
                           if !set.isDone, !set.hasReps, let id = set.id {
                               keypad = KeypadTarget(setId: id, input: .reps)
                               return
                           }
                           if let updated = try? service.toggle(set) { onCheck(updated) }
                       },
                       editing: keypad?.setId == set.id ? keypad?.input : nil,
                       onEdit: { input in if let id = set.id { keypad = KeypadTarget(setId: id, input: input) } })
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button("Supprimer", role: .destructive) { attempt { try service.delete(set) } }
                }
            }
            Button { attempt { try service.addSet(to: entry.entry.id!) } } label: { Label("Ajouter une série", systemImage: "plus.circle") }
                .font(.subheadline.weight(.medium))
            if entry.kind != .cardio {
                VStack(alignment: .leading, spacing: 4) {
                    Button {
                        voiceMessage = nil
                        dictation.toggle { text in logSpoken(text) }
                    } label: {
                        Label(dictation.isListening ? "Je t'écoute… (touche pour arrêter)" : "Dicter la série",
                              systemImage: dictation.isListening ? "waveform" : "mic")
                            .symbolEffect(.variableColor.iterative, isActive: dictation.isListening)
                    }
                    .font(.subheadline.weight(.medium))
                    .tint(dictation.isListening ? .red : .fonte)
                    if dictation.isListening, !dictation.heard.isEmpty {
                        Text("« \(dictation.heard) »").font(.caption).foregroundStyle(.secondary)
                    } else if let error = dictation.error {
                        Text(error).font(.caption).foregroundStyle(.red)
                    } else if let voiceMessage {
                        Text(voiceMessage).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            HStack {
                Button { showDetail = true } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            if let letter = entry.entry.superset {
                                Text(letter).font(.caption.bold()).padding(.horizontal, 6).background(.fonteFill, in: .capsule).foregroundStyle(.white)
                            }
                            Text(entry.exercise.name).font(.title3.bold()).foregroundStyle(.primary).multilineTextAlignment(.leading)
                        }
                        Text("\(entry.entry.repMin)–\(entry.entry.repMax) \(columns.reps) · repos \(Format.clock(entry.entry.restSeconds))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                Spacer()
                optionsMenu
            }
            .textCase(nil)
        }
        .onDisappear { dictation.finish() }
        .sheet(isPresented: $showDetail) { NavigationStack { ExerciseDetailView(exercise: entry.exercise) } }
        .sheet(isPresented: $showPlates) {
            NavigationStack {
                PlatesSheet(target: entry.sets.first { !$0.isDone && $0.type.isWorking }?.weight ?? entry.sets.last?.weight ?? 60)
            }
            .presentationDetents([.medium])
        }
    }
}

extension EntrySection {
    /// Le menu « … » de l'exercice, avec ses confirmations.
    private var optionsMenu: some View {
        Menu {
            if entry.kind == .weight {
                Button { addWarmups() } label: { Label("Échauffement automatique", systemImage: "flame") }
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
            Picker("Superset", selection: superset) {
                Text("Aucun").tag("")
                ForEach(["A", "B", "C", "D"], id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.menu)
            Button { noteText = entry.exercise.notes ?? ""; editingNote = true } label: { Label("Note épinglée", systemImage: "pin") }
            Button(role: .destructive) {
                // Rien de fait : rien à perdre, on retire sans demander.
                if entry.doneSets.isEmpty { attempt { try service.remove(entry.entry) } } else { confirmRemove = true }
            } label: { Label("Retirer de la séance", systemImage: "trash") }
        } label: {
            Image(systemName: "ellipsis.circle").font(.title2).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
        }
        .accessibilityLabel("Options de \(entry.exercise.name)")
        .confirmationDialog("Retirer \(entry.exercise.name) ?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Retirer de la séance", role: .destructive) { attempt { try service.remove(entry.entry) } }
        } message: {
            Text("Ses séries déjà faites seront perdues.")
        }
        .alert("Note épinglée", isPresented: $editingNote) {
            TextField("Réglage du siège, prise…", text: $noteText)
            Button("Enregistrer") { saveNote() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Elle réapparaît à chaque fois que tu fais cet exercice.")
        }
    }

    /// Même lettre : exercices enchaînés sans repos, pour cette séance.
    private var superset: Binding<String> {
        Binding(get: { entry.entry.superset ?? "" }, set: { letter in
            var updated = entry.entry
            updated.superset = letter.isEmpty ? nil : letter
            attempt { try service.update(updated) }
        })
    }

    private func saveNote() {
        let text = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        var exercise = entry.exercise
        exercise.notes = text.isEmpty ? nil : text
        attempt { try service.save(exercise) }
    }

    /// Une série dite à voix haute : remplit et coche la prochaine série pas faite (comme « Dicter la série » du site).
    /// Échauffement automatique : si rien n'est ajouté, on dit pourquoi au lieu de ne rien faire.
    private func addWarmups() {
        do {
            let result = try service.addWarmups(to: entry.entry.id!, equipment: entry.exercise.equipment,
                                                step: entry.exercise.incrementKg, suggested: entry.suggestion?.weight)
            switch result {
            case .added(let count): voiceMessage = count == 1 ? "1 série d'échauffement ajoutée." : "\(count) séries d'échauffement ajoutées."
            case .noTarget: voiceMessage = "Indique d'abord la charge de ta première série : l'échauffement se calcule à partir d'elle."
            case .tooLight: voiceMessage = "Charge trop légère pour un échauffement : commence directement."
            }
        } catch {
            voiceMessage = "Échauffement non ajouté : \(error.localizedDescription)"
        }
    }

    fileprivate func logSpoken(_ text: String) {
        let spoken = SpokenSet.parse(text)
        guard let reps = spoken.reps else {
            voiceMessage = "Je n'ai pas compris « \(text) ». Dis par exemple « 80 kilos, 8 reps, effort 8 »."
            return
        }
        if let ends = RestTimer.shared.endsAt, ends.timeIntervalSinceNow > 3 {
            voiceMessage = "Repos en cours : encore \(Format.clock(Int(ends.timeIntervalSinceNow))). Attends la fin, ou passe le repos."
            return
        }
        guard let entryId = entry.entry.id else { return }
        do {
            var set = entry.sets.first { !$0.isDone }
            if set == nil {
                try service.addSet(to: entryId)
                set = try AppDatabase.shared.writer.read { db in
                    try WorkoutSet.filter(sql: "entryId = ?", arguments: [entryId]).order(sql: "position DESC").fetchOne(db)
                }
            }
            guard var target = set else { return }
            if entry.kind != .time, let weight = spoken.weight { target.weight = weight }
            target.reps = reps
            if let rpe = spoken.rpe { target.rpe = rpe }
            try service.save(target)
            let done = try service.toggle(target)
            onCheck(done)
            let number = (entry.workingSets.firstIndex { $0.id == target.id } ?? entry.workingSets.count) + 1
            let what = entry.kind == .time ? "\(reps) s" : Format.set(kind: entry.kind, weight: target.weight, reps: reps)
            voiceMessage = "Série \(number) enregistrée : \(what)\(spoken.rpe.map { ", effort \(Format.number($0))" } ?? "")."
        } catch {
            voiceMessage = "Série non enregistrée : \(error.localizedDescription)"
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
    /// La case ouverte dans le pavé de la séance, s'il y en a une.
    var editing: SetInput? = nil
    var onEdit: (SetInput) -> Void = { _ in }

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
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel(number.map { Text("Série \($0), type et effort") } ?? Text("Série d'échauffement, type et effort"))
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
            // Toucher une case ouvre le pavé de la séance (pas le clavier d'iOS).
            if kind.columns.weight != nil {
                valueButton(set.weight, input: .weight).frame(width: weightWidth)
            }
            valueButton(set.reps.map(Double.init), input: .reps).frame(width: repsWidth)
            Button(action: onCheck) {
                Image(systemName: set.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(set.isDone ? Color.green : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: checkWidth, height: checkWidth)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(set.isDone ? "Décocher la série" : "Valider la série")
            .sensoryFeedback(.impact(weight: .medium), trigger: set.isDone)
        }
        // Des zones de 44 points sans rallonger la ligne.
        .padding(.vertical, -4)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .listRowBackground(set.isDone ? Color.green.opacity(0.14) : nil)
    }

    private func valueButton(_ value: Double?, input: SetInput) -> some View {
        Button { onEdit(input) } label: {
            Text(value.map { Format.number($0) } ?? "–")
                .foregroundStyle(value == nil ? Color.secondary : Color.primary)
                .frame(maxWidth: .infinity)
                .modifier(SetField())
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(editing == input ? Color.fonte : .clear, lineWidth: 2)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(input == .weight ? (kind.columns.weight ?? "charge") : kind.columns.reps)
        .accessibilityValue(value.map { Format.number($0) } ?? "vide")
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
    static let check: CGFloat = 44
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
