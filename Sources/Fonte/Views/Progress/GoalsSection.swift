import SwiftUI
import GRDB
import FonteKit

/// Les objectifs chiffrés, dans Progrès : où on en est, et la date estimée au rythme actuel.
struct GoalsSection: View {
    @State private var goals = LiveQuery<[GoalStatus]>([]) { db in try Queries.goals(db) }
    @State private var adding = false
    @State private var editing: GoalStatus?

    var body: some View {
        Section {
            ForEach(goals.value) { status in
                Button { editing = status } label: { GoalRow(status: status) }
                    .tint(.primary)
                    .swipeActions {
                        Button(role: .destructive) {
                            attempt { _ = try AppDatabase.shared.writer.write { db in try status.goal.delete(db) } }
                        } label: { Label("Supprimer", systemImage: "trash") }
                    }
            }
            Button { adding = true } label: { Label("Nouvel objectif", systemImage: "plus") }
        } header: {
            Text("Objectifs")
        } footer: {
            Text(goals.value.isEmpty
                 ? "Une charge à atteindre sur un exercice, ou un poids de corps. Fonte suit ta progression et estime la date."
                 : "La date vient de ta tendance des 12 dernières semaines. C'est une estimation, pas une promesse.")
        }
        .sheet(isPresented: $adding) { GoalEditor(status: nil) }
        .sheet(item: $editing) { GoalEditor(status: $0) }
    }
}

private struct GoalRow: View {
    let status: GoalStatus

    private var title: String {
        switch status.goal.kind {
        case .lift: status.exercise?.name ?? String(localized: "Exercice supprimé")
        case .bodyWeight: String(localized: "Poids de corps")
        }
    }

    private var detail: String {
        if status.isReached { return String(localized: "Objectif atteint") }
        guard let current = status.current else {
            return status.goal.kind == .lift ? String(localized: "Pas encore de série notée") : String(localized: "Pas encore de pesée")
        }
        let now = Format.kg((current * 10).rounded() / 10)
        guard let date = status.projection else { return String(localized: "Aujourd'hui \(now)") }
        return String(localized: "Aujourd'hui \(now) · vers le \(date.formatted(.dateTime.day().month(.wide).year()))")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.headline).lineLimit(2)
                Spacer()
                if status.isReached { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                Text(Format.kg(status.goal.target)).font(.headline).monospacedDigit()
            }
            ProgressView(value: status.progress).tint(status.isReached ? .green : .fonte)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Fixer un objectif, ou en changer la cible.
private struct GoalEditor: View {
    @Environment(\.dismiss) private var dismiss
    let status: GoalStatus?

    @State private var kind: PersonalGoal.Kind = .lift
    @State private var exercise: Exercise?
    @State private var target: Double?
    /// Où on en est, pour situer la cible.
    @State private var current: Double?
    @State private var picking = false

    private var canSave: Bool {
        guard let target, target > 0, target < 1000 else { return false }
        return status != nil || (kind == .lift ? exercise?.kind.hasOneRepMax == true : current != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                if status == nil {
                    Picker("Type d'objectif", selection: $kind) {
                        Text("Charge").tag(PersonalGoal.Kind.lift)
                        Text("Poids de corps").tag(PersonalGoal.Kind.bodyWeight)
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    if kind == .lift {
                        if status == nil {
                            Button { picking = true } label: {
                                LabeledContent("Exercice", value: exercise?.name ?? String(localized: "À choisir"))
                            }
                            .tint(.primary)
                        } else {
                            LabeledContent("Exercice", value: exercise?.name ?? "—")
                        }
                    }
                    if let current {
                        LabeledContent(kind == .lift ? "1RM estimé aujourd'hui" : "Poids aujourd'hui", value: Format.kg((current * 10).rounded() / 10))
                    }
                    LabeledContent("Cible (kg)") {
                        TextField(kind == .lift ? "100" : "75", value: $target, format: .number)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                } footer: {
                    if kind == .lift {
                        Text("La cible se compare à ton 1RM estimé : la charge que tu pourrais soulever une fois, calculée d'après tes séries. Pas besoin de tester ton maximum.")
                    } else if current == nil {
                        Text("Note d'abord une pesée dans l'onglet Corps.")
                    } else {
                        Text("Comparée à la moyenne de tes pesées sur 7 jours.")
                    }
                }
            }
            .navigationTitle(status == nil ? "Nouvel objectif" : "Objectif")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Enregistrer", action: save).disabled(!canSave) }
            }
            .sheet(isPresented: $picking) { ExercisePicker(oneRepMaxOnly: true) { exercise = $0 } }
            .onAppear {
                guard let status else { return }
                kind = status.goal.kind
                exercise = status.exercise
                target = status.goal.target
            }
            .task(id: "\(kind.rawValue)-\(exercise?.id ?? 0)") { loadCurrent() }
        }
        .presentationDetents([.medium, .large])
    }

    private func loadCurrent() {
        let id = exercise?.id
        let isLift = kind == .lift
        current = try? AppDatabase.shared.writer.read { db -> Double? in
            if isLift {
                guard let id else { return nil }
                return Queries.liftValue(try Queries.liftPoints(exerciseId: id, db))
            }
            return Queries.weightValue(try Queries.weightPoints(db))
        }
    }

    private func save() {
        guard let target else { return }
        attempt {
            try AppDatabase.shared.writer.write { db in
                if var goal = status?.goal {
                    // Le départ reste, sauf si la cible change de sens : la progression repart alors d'aujourd'hui.
                    if let current, (goal.target >= goal.start) != (target >= goal.start) { goal.start = current }
                    goal.target = target
                    try goal.update(db)
                } else {
                    var goal = PersonalGoal(kind: kind, exerciseId: kind == .lift ? exercise?.id : nil, target: target, start: current ?? 0)
                    try goal.insert(db)
                }
            }
        }
        dismiss()
    }
}
