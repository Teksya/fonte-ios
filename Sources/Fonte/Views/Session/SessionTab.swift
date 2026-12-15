import SwiftUI
import FonteKit

/// L'onglet Séance : la séance en cours, ou le choix de la prochaine.
struct SessionTab: View {
    @State private var active = LiveQuery<WorkoutDetail?>(nil) { db in try Queries.activeDetail(db) }

    var body: some View {
        NavigationStack {
            if let detail = active.value {
                ActiveWorkoutView(detail: detail)
                    // Dès le début de la séance : l'app reste éveillée pour que les bips du repos sonnent à l'heure,
                    // même quand la série est cochée depuis la montre, téléphone verrouillé.
                    .onAppear { RestSound.hold() }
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
                Section {
                    NextRoutineCard(detail: next) { attempt { try service.start(routineId: next.routine.id) } }
                        .cardRow()
                }
            }
            Section("Séances types") {
                ForEach(data.value.routines) { detail in
                    Button { attempt { try service.start(routineId: detail.routine.id) } } label: {
                        RoutineRow(detail: detail)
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
        .toolbar {
            NavigationLink { HistoryView() } label: { Label("Historique", systemImage: "clock.arrow.circlepath") }
        }
        .sheet(isPresented: $showPrograms) { ProgramPicker() }
        .navigationDestination(item: $editing) { id in RoutineEditor(routineId: id) }
    }
}

/// La prochaine séance de la rotation, en grand, avec son bouton Démarrer.
private struct NextRoutineCard: View {
    let detail: RoutineDetail
    var start: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Prochaine séance").font(.subheadline.weight(.semibold)).foregroundStyle(.fonte)
                Text(detail.routine.name).font(.title.bold())
                if let lastDone = detail.lastDone {
                    Text("Dernière fois \(lastDone.formatted(.relative(presentation: .named)))").font(.footnote).foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(detail.items.prefix(6), id: \.item.id) { pair in
                    Label {
                        Text(pair.exercise.name).lineLimit(1)
                    } icon: {
                        Text("\(pair.item.sets)×").monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                }
                if detail.items.count > 6 {
                    Text("et \(detail.items.count - 6) autre\(detail.items.count - 6 > 1 ? "s" : "")").font(.footnote).foregroundStyle(.secondary)
                }
            }
            Button(action: start) {
                Label("Démarrer", systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .glassButton(prominent: true)
            .tint(.fonte)
        }
        .padding(18)
        .cardBackground()
    }
}

private struct RoutineRow: View {
    let detail: RoutineDetail

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(detail.routine.name).font(.headline)
                Text(detail.items.map(\.exercise.name).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                if let lastDone = detail.lastDone {
                    Text("Dernière fois \(lastDone.formatted(.relative(presentation: .named)))").font(.caption2).foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 8)
            Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(.fonte)
        }
        .contentShape(.rect)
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
