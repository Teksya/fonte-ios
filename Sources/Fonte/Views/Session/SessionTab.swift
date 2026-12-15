import SwiftUI
import FonteKit

/// L'onglet Séance : la séance en cours, ou le choix de la prochaine.
struct SessionTab: View {
    @State private var active = LiveQuery<WorkoutDetail?>(nil) { db in try Queries.activeDetail(db) }

    var body: some View {
        NavigationStack {
            if let detail = active.value {
                ActiveWorkoutView(detail: detail)
            } else {
                StartWorkoutView()
            }
        }
    }
}

struct StartWorkoutView: View {
    @State private var data = LiveQuery<(routines: [RoutineDetail], next: Int64?)>(([], nil)) { db in
        (try Queries.routines(db), try Queries.nextRoutineId(db))
    }
    @State private var showPrograms = false
    @State private var editing: Int64?

    private var service: WorkoutService { WorkoutService() }

    var body: some View {
        List {
            if let next = data.value.routines.first(where: { $0.routine.id == data.value.next }) {
                Section("Prochaine séance") {
                    Button { attempt { try service.start(routineId: next.routine.id) } } label: {
                        RoutineRow(detail: next, highlight: true)
                    }
                    .tint(.primary)
                }
            }
            Section("Séances types") {
                ForEach(data.value.routines) { detail in
                    Button { attempt { try service.start(routineId: detail.routine.id) } } label: {
                        RoutineRow(detail: detail, highlight: false)
                    }
                    .tint(.primary)
                    .contextMenu {
                        Button { editing = detail.routine.id } label: { Label("Modifier", systemImage: "pencil") }
                    }
                }
                NavigationLink { RoutineEditor(routineId: nil) } label: { Label("Nouvelle séance type", systemImage: "plus") }
                Button { showPrograms = true } label: { Label("Changer de programme", systemImage: "list.bullet.rectangle") }
            }
            Section {
                Button { attempt { try service.start(routineId: nil) } } label: { Label("Séance libre", systemImage: "bolt") }
            } footer: {
                Text("Tu ajoutes les exercices au fur et à mesure. Appui long sur une séance type pour la modifier.")
            }
        }
        .navigationTitle("Séance")
        .sheet(isPresented: $showPrograms) { ProgramPicker() }
        .navigationDestination(item: $editing) { id in RoutineEditor(routineId: id) }
    }
}

private struct RoutineRow: View {
    let detail: RoutineDetail
    let highlight: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(detail.routine.name).font(highlight ? .title3.bold() : .headline)
                Text(detail.items.map(\.exercise.name).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                if let lastDone = detail.lastDone {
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
                    if let pending { attempt { try WorkoutService().install(pending) } }
                    dismiss()
                }
            } message: {
                Text("Tes séances types actuelles sont archivées. Ton historique ne bouge pas.")
            }
        }
    }
}
