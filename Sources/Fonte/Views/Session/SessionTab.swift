import SwiftUI
import SwiftData
import FonteKit

/// L'onglet Séance : la séance en cours, ou le choix de la prochaine.
struct SessionTab: View {
    @Query(filter: #Predicate<Workout> { $0.endedAt == nil }, sort: \Workout.startedAt, order: .reverse) private var active: [Workout]

    var body: some View {
        NavigationStack {
            if let workout = active.first {
                ActiveWorkoutView(workout: workout)
            } else {
                StartWorkoutView()
            }
        }
    }
}

struct StartWorkoutView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Routine> { !$0.isArchived }, sort: \Routine.sort) private var routines: [Routine]
    @Query(filter: #Predicate<Workout> { $0.endedAt != nil }, sort: \Workout.startedAt, order: .reverse) private var finished: [Workout]
    @State private var showPrograms = false

    private var service: WorkoutService { WorkoutService(context: context) }

    var body: some View {
        List {
            if let next = service.nextRoutine() {
                Section("Prochaine séance") {
                    Button { service.start(routine: next) } label: {
                        RoutineRow(routine: next, lastDone: lastDone(next), highlight: true)
                    }
                    .tint(.primary)
                }
            }
            Section("Séances types") {
                ForEach(routines) { routine in
                    Button { service.start(routine: routine) } label: {
                        RoutineRow(routine: routine, lastDone: lastDone(routine), highlight: false)
                    }
                    .tint(.primary)
                }
                NavigationLink { RoutineEditor(routine: nil) } label: {
                    Label("Nouvelle séance type", systemImage: "plus")
                }
                Button { showPrograms = true } label: {
                    Label("Changer de programme", systemImage: "list.bullet.rectangle")
                }
            }
            Section {
                Button { service.start(routine: nil) } label: {
                    Label("Séance libre", systemImage: "bolt")
                }
            } footer: {
                Text("Tu ajoutes les exercices au fur et à mesure.")
            }
        }
        .navigationTitle("Séance")
        .sheet(isPresented: $showPrograms) { ProgramPicker() }
    }

    private func lastDone(_ routine: Routine) -> Date? {
        finished.first { $0.routine?.persistentModelID == routine.persistentModelID }?.startedAt
    }
}

private struct RoutineRow: View {
    let routine: Routine
    let lastDone: Date?
    let highlight: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(routine.name).font(highlight ? .title3.bold() : .headline)
                Text(routine.orderedItems.compactMap { $0.exercise?.name }.joined(separator: ", "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                if let lastDone {
                    Text("Dernière fois \(lastDone.formatted(.relative(presentation: .named)))").font(.caption2).foregroundStyle(.tertiary)
                }
            }
            Spacer()
            Image(systemName: "play.circle.fill").font(highlight ? .largeTitle : .title2).foregroundStyle(.orange)
        }
        .padding(.vertical, highlight ? 6 : 0)
    }
}

/// Changer de programme : les séances types actuelles sont archivées, l'historique reste.
struct ProgramPicker: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var pending: Program?

    var body: some View {
        NavigationStack {
            List(Program.all) { program in
                Button { pending = program } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(program.title).font(.headline)
                        Text(program.summary).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .tint(.primary)
            }
            .navigationTitle("Programmes")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .confirmationDialog("Remplacer tes séances types ?", isPresented: .init(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible) {
                Button("Installer \(pending?.title ?? "")") {
                    if let pending { Seeder.install(pending, in: context) }
                    dismiss()
                }
            } message: {
                Text("Tes séances types actuelles sont archivées. Ton historique ne bouge pas.")
            }
        }
    }
}
