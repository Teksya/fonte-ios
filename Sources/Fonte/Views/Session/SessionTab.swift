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
    @State private var sharing: RoutineDetail?
    @State private var missing = MissingSetsRow.query()
    @Environment(\.scenePhase) private var scenePhase
    /// Lu pour que l'écran se redessine quand l'objectif change dans le profil.
    @AppStorage("bodyProfile") private var profileData: Data?

    private var service: WorkoutService { WorkoutService() }

    var body: some View {
        let _ = profileData
        List {
            if let next = data.value.routines.first(where: { $0.routine.id == data.value.next }) {
                Section {
                    NextRoutineCard(detail: next) { attempt { try service.start(routineId: next.routine.id) } }
                        .cardRow()
                }
            }
            // Sans objectif dans le profil, pas de section vide.
            if ProfileStore.load().trainingDaysPerWeek > 0 {
                Section {
                    WeekGoalRow()
                    if !missing.value.isEmpty { MissingSetsRow(missing: missing.value) }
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
                        if !detail.items.isEmpty {
                            Button { sharing = detail } label: { Label("Partager", systemImage: "square.and.arrow.up") }
                        }
                    }
                }
                NavigationLink { RoutineEditor(routineId: nil) } label: { Label("Nouvelle séance type", systemImage: "plus") }
                Button { showPrograms = true } label: { Label("Programmes tout faits", systemImage: "list.bullet.rectangle") }
                if data.value.routines.count > 1 {
                    NavigationLink { RotationOrderView() } label: { Label("Ordre de la rotation", systemImage: "arrow.up.arrow.down") }
                }
                NavigationLink { ArchivedRoutinesView() } label: { Label("Séances types archivées", systemImage: "archivebox") }
            }
            Section {
                Button { attempt { try service.start(routineId: nil) } } label: { Label("Séance libre", systemImage: "bolt") }
            } footer: {
                Text("Tu ajoutes les exercices au fur et à mesure. Appui long sur une séance type pour la modifier ou la partager.")
            }
        }
        .navigationTitle("Séance")
        .toolbar {
            NavigationLink { HistoryView() } label: { Label("Historique", systemImage: "clock.arrow.circlepath") }
        }
        .sheet(isPresented: $showPrograms) { ProgramPicker() }
        .sheet(item: $sharing) { ShareRoutineView(detail: $0) }
        .onChange(of: profileData) { missing = MissingSetsRow.query() }
        // Un nouveau jour peut ouvrir une nouvelle semaine.
        .onChange(of: scenePhase) { _, phase in if phase == .active { missing = MissingSetsRow.query() } }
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
                if DeloadPlan.weeks > 0 {
                    Text(DeloadPlan.isDeloadWeek() ? "Semaine de décharge" : "Semaine \(DeloadPlan.week()) sur \(DeloadPlan.weeks), décharge ensuite")
                        .font(.caption.weight(.semibold)).foregroundStyle(DeloadPlan.isDeloadWeek() ? .green : .secondary)
                }
                Text(detail.routine.name).font(.title.bold())
                if let notes = detail.routine.notes, !notes.isEmpty {
                    Text(notes).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                }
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
            .tint(.fonteFill)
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
                if let notes = detail.routine.notes, !notes.isEmpty {
                    Text(notes).font(.caption).foregroundStyle(.fonte).lineLimit(1)
                }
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

/// Les programmes tout faits : leurs séances types s'ajoutent à la rotation, ou la remplacent (les actuelles sont archivées).
/// Comme le bouton « Programme tout fait » du site (src/programs.ts).
struct ProgramPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var pending: Program?
    @State private var activeCount = LiveQuery<Int>(0) { db in
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM routine WHERE isArchived = 0") ?? 0
    }

    var body: some View {
        NavigationStack {
            List(Program.all) { program in
                Button { pending = program } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(program.title).font(.headline)
                        Text(program.summary).font(.subheadline).foregroundStyle(.secondary)
                        Text(program.routines.map(\.name).joined(separator: ", ")).font(.caption).foregroundStyle(.tertiary)
                        ProgramCycleLabel(program: program)
                    }
                }
                .tint(.primary)
            }
            .navigationTitle("Programmes")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .confirmationDialog("Installer \(pending?.title ?? "") ?", isPresented: .init(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                                titleVisibility: .visible, presenting: pending) { program in
                if activeCount.value > 0 {
                    Button("Ajouter à mes séances types") { install(program, replacing: false) }
                    Button("Remplacer mes séances types", role: .destructive) { install(program, replacing: true) }
                } else {
                    Button("Installer") { install(program, replacing: false) }
                }
            } message: { _ in
                Text(activeCount.value > 0
                     ? "Ajouter : ses séances se placent à la fin de ta rotation. Remplacer : tes séances types actuelles sont archivées, tu pourras les restaurer. Ton historique ne bouge pas."
                     : "Ses séances deviennent ta rotation.")
            }
        }
    }

    private func install(_ program: Program, replacing: Bool) {
        attempt {
            try WorkoutService().install(program, replacing: replacing)
            DeloadPlan.adopt(program, replacing: replacing)
        }
        dismiss()
    }
}

/// « Cycle de 4 semaines, puis une semaine de décharge », pour les programmes en cycles.
struct ProgramCycleLabel: View {
    let program: Program

    var body: some View {
        if let weeks = program.cycleWeeks {
            Label("Cycle de \(weeks) semaines, puis une semaine de décharge", systemImage: "arrow.triangle.2.circlepath")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// L'ordre de la rotation : glisser les séances types pour le changer.
struct RotationOrderView: View {
    @State private var data = LiveQuery<(routines: [Routine], next: Int64?)>(([], nil)) { db in
        (try Routine.filter(sql: "isArchived = 0").order(sql: "sort, id").fetchAll(db), try Queries.nextRoutineId(db))
    }

    var body: some View {
        List {
            Section {
                ForEach(data.value.routines) { routine in
                    HStack {
                        Text(routine.name)
                        Spacer()
                        if routine.id == data.value.next {
                            Text("Prochaine").font(.caption.bold()).foregroundStyle(.fonte)
                        }
                    }
                }
                .onMove { source, destination in
                    var ids = data.value.routines.compactMap(\.id)
                    ids.move(fromOffsets: source, toOffset: destination)
                    attempt { try WorkoutService().reorder(routineIds: ids) }
                }
            } footer: {
                Text("Les séances types tournent dans cet ordre : après la dernière faite vient la suivante de la liste. Fais glisser pour changer l'ordre.")
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Ordre de la rotation")
    }
}

/// Les séances types archivées : les restaurer (elles reviennent à la fin de la rotation) ou les supprimer.
struct ArchivedRoutinesView: View {
    @State private var routines = LiveQuery<[RoutineSummary]>([]) { db in
        try Routine.filter(sql: "isArchived = 1").order(sql: "name COLLATE NOCASE").fetchAll(db).map { routine -> RoutineSummary in
            let names = try String.fetchAll(db, sql: """
                SELECT exercise.name FROM routineItem JOIN exercise ON exercise.id = routineItem.exerciseId
                WHERE routineItem.routineId = ? ORDER BY routineItem.sort
                """, arguments: [routine.id])
            return RoutineSummary(routine: routine, exercises: names)
        }
    }
    @State private var deleting: Routine?

    struct RoutineSummary: Identifiable, Hashable {
        var routine: Routine
        var exercises: [String]
        var id: Int64? { routine.id }
    }

    var body: some View {
        List {
            Section {
                if routines.value.isEmpty {
                    Text("Aucune séance type archivée.").foregroundStyle(.secondary)
                }
                ForEach(routines.value) { summary in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(summary.routine.name).font(.headline)
                        if let notes = summary.routine.notes, !notes.isEmpty {
                            Text(notes).font(.caption).foregroundStyle(.fonte).lineLimit(1)
                        }
                        Text(summary.exercises.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    .swipeActions {
                        Button(role: .destructive) { deleting = summary.routine } label: { Label("Supprimer", systemImage: "trash") }
                        Button { restore(summary.routine) } label: { Label("Restaurer", systemImage: "arrow.uturn.left") }
                            .tint(.fonte)
                    }
                    .contextMenu {
                        Button { restore(summary.routine) } label: { Label("Restaurer", systemImage: "arrow.uturn.left") }
                    }
                }
            } footer: {
                if !routines.value.isEmpty {
                    Text("Balaye une séance type vers la gauche pour la restaurer (elle revient à la fin de la rotation) ou la supprimer.")
                }
            }
        }
        .navigationTitle("Archivées")
        .confirmationDialog("Supprimer cette séance type ?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { routine in
            Button("Supprimer \(routine.name)", role: .destructive) {
                attempt { _ = try AppDatabase.shared.writer.write { db in try routine.delete(db) } }
            }
        } message: { _ in
            Text("Les séances déjà faites restent dans l'historique.")
        }
    }

    private func restore(_ routine: Routine) {
        guard let id = routine.id else { return }
        attempt { try WorkoutService().restore(routineId: id) }
    }
}

// MARK: - Séance faite → séance type

extension WorkoutService {
    /// Une séance type tirée d'une séance faite : mêmes exercices, séries de travail, fourchettes, repos et supersets.
    /// Elle se place à la fin de la rotation. Les charges n'y sont pas : elles viennent toujours de la dernière fois.
    func createRoutine(from detail: WorkoutDetail) throws -> Int64? {
        try database.writer.write { db in
            let name = try Self.freeRoutineName(detail.workout.name, db)
            let last = try Int.fetchOne(db, sql: "SELECT MAX(sort) FROM routine WHERE isArchived = 0") ?? -1
            var routine = Routine(name: name, sort: last + 1)
            try routine.insert(db)
            for (index, entry) in detail.entries.filter({ !$0.doneSets.isEmpty }).enumerated() {
                let working = entry.doneSets.filter { $0.type.isWorking }.count
                var line = RoutineItem(routineId: routine.id!, exerciseId: entry.entry.exerciseId, sort: index, sets: max(1, working),
                                       repMin: entry.entry.repMin, repMax: entry.entry.repMax, restSeconds: entry.entry.restSeconds,
                                       superset: entry.entry.superset)
                try line.insert(db)
            }
            return routine.id
        }
    }
}

// MARK: - Programmes tout faits

extension WorkoutService {
    /// Installe un programme tout fait, comme installProgram() de src/programs.ts. `replacing` : les séances types actives
    /// sont d'abord archivées (rien n'est supprimé) ; sinon ses séances s'ajoutent à la fin de la rotation.
    /// Ses exercices : celui du même nom revient s'il était archivé ; absent, il est recopié du catalogue.
    func install(_ program: Program, replacing: Bool) throws {
        try database.writer.write { db in
            if replacing { try db.execute(sql: "UPDATE routine SET isArchived = 1 WHERE isArchived = 0") }
            var ids: [String: Int64] = [:]
            for name in Set(program.routines.flatMap { $0.items.map(\.exercise) }) {
                if var own = try Exercise.filter(sql: "name = ?", arguments: [name]).order(sql: "isArchived").fetchOne(db) {
                    if own.isArchived {
                        own.isArchived = false
                        try own.save(db)
                    }
                    ids[name] = own.id
                } else if let template = Catalog.exercise(named: name) {
                    var copy = Exercise(template: template)
                    try copy.insert(db)
                    ids[name] = copy.id
                }
            }
            // Un nom déjà pris dans la rotation reçoit un numéro : la synchro rapproche les séances types par leur nom.
            var taken = try Set(String.fetchAll(db, sql: "SELECT name FROM routine WHERE isArchived = 0").map { $0.lowercased() })
            var sort = try Int.fetchOne(db, sql: "SELECT MAX(sort) FROM routine WHERE isArchived = 0") ?? -1
            for spec in program.routines {
                var name = spec.name
                var number = 2
                while taken.contains(name.lowercased()) {
                    name = "\(spec.name) (\(number))"
                    number += 1
                }
                taken.insert(name.lowercased())
                sort += 1
                var routine = Routine(name: name, notes: program.title, sort: sort)
                try routine.insert(db)
                for (index, item) in spec.items.enumerated() {
                    guard let exerciseId = ids[item.exercise] else { continue }
                    var line = RoutineItem(routineId: routine.id!, exerciseId: exerciseId, sort: index, sets: item.sets,
                                           repMin: item.repMin, repMax: item.repMax, restSeconds: item.rest)
                    try line.insert(db)
                }
            }
        }
    }
}
