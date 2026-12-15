import SwiftUI
import UIKit
import SwiftData
import FonteKit

/// La séance en cours : un bloc par exercice, une ligne par série, le repos qui se lance quand on coche.
struct ActiveWorkoutView: View {
    @Environment(\.modelContext) private var context
    @Environment(RestTimer.self) private var timer
    @Bindable var workout: Workout

    @State private var picker: PickerMode?
    @State private var finishing = false
    @State private var confirmCancel = false
    @State private var editMode: EditMode = .inactive

    enum PickerMode: Identifiable {
        case add, replace(WorkoutEntry)
        var id: String { switch self { case .add: "add"; case .replace(let e): "replace-\(e.persistentModelID.hashValue)" } }
    }

    private var service: WorkoutService { WorkoutService(context: context) }

    var body: some View {
        List {
            Section {
                WorkoutHeader(workout: workout)
            }
            if editMode.isEditing {
                Section("Ordre des exercices") {
                    ForEach(workout.orderedEntries) { entry in
                        Label(entry.exercise?.name ?? "?", systemImage: "line.3.horizontal")
                    }
                    .onMove { service.move(workout, from: $0, to: $1) }
                }
            } else {
                ForEach(workout.orderedEntries) { entry in
                    EntrySection(entry: entry, onCheck: { set in checked(set, in: entry) }, onReplace: { picker = .replace(entry) })
                }
            }
            Section {
                Button { picker = .add } label: { Label("Ajouter un exercice", systemImage: "plus.circle.fill") }
                Button("Annuler la séance", role: .destructive) { confirmCancel = true }
            }
            Color.clear.frame(height: timer.isRunning ? 90 : 0).listRowBackground(Color.clear)
        }
        .listSectionSpacing(.compact)
        .environment(\.editMode, $editMode)
        .navigationTitle(workout.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(editMode.isEditing ? "OK" : "Réordonner") { withAnimation { editMode = editMode.isEditing ? .inactive : .active } }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Terminer") { finishing = true }.bold().tint(.orange)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if timer.isRunning { RestBar().padding(.horizontal).padding(.bottom, 6) }
        }
        .sheet(item: $picker) { mode in
            ExercisePicker { exercise in
                switch mode {
                case .add: service.add(exercise, to: workout)
                case .replace(let entry): service.replace(entry, with: exercise)
                }
            }
        }
        .sheet(isPresented: $finishing) { FinishSheet(workout: workout) }
        .confirmationDialog("Annuler la séance ?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Annuler la séance et ses séries", role: .destructive) {
                timer.endAll()
                service.cancel(workout)
            }
        } message: {
            Text("Les séries notées seront perdues.")
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    /// Une série cochée : repos de l'exercice, sauf au milieu d'un superset (on enchaîne).
    private func checked(_ set: WorkoutSet, in entry: WorkoutEntry) {
        guard set.isDone else { timer.stop(); return }
        let entries = workout.orderedEntries
        var rest = entry.restSeconds
        if let letter = entry.superset {
            let group = entries.filter { $0.superset == letter }
            if group.last?.persistentModelID != entry.persistentModelID { rest = 0 }
        }
        if set.type == .warmup { rest = min(rest, 60) }

        // La prochaine série à faire : dans le superset d'abord, puis dans l'exercice, puis dans les suivants.
        let ordered = entries.drop(while: { $0.persistentModelID != entry.persistentModelID })
        let following = Array(ordered.dropFirst()) + Array(entries.prefix(while: { $0.persistentModelID != entry.persistentModelID }))
        let candidates = entry.superset.map { letter in following.filter { $0.superset == letter } } ?? []
        let nextPair = (candidates + [entry] + following).lazy.compactMap { e in e.orderedSets.first { !$0.isDone }.map { (e, $0) } }.first

        guard rest > 0 else { timer.stop(); return }
        let label: String
        var target: String?
        if let pair = nextPair {
            let (e, s) = pair
            let number = (e.orderedSets.filter { $0.type.isWorking }.firstIndex { $0.persistentModelID == s.persistentModelID } ?? 0) + 1
            label = "\(e.exercise?.name ?? "") · série \(number)/\(e.orderedSets.filter { $0.type.isWorking }.count)"
            target = Format.set(kind: e.kind, weight: s.weight, reps: s.reps)
        } else {
            label = "Dernière série faite"
        }
        timer.start(seconds: rest, workout: workout, next: label, target: target)
    }
}

private struct WorkoutHeader: View {
    let workout: Workout

    var body: some View {
        HStack {
            stat("Durée") { Text(workout.startedAt, style: .timer).monospacedDigit() }
            Divider()
            stat("Séries") { Text("\(workout.workingSetCount)") }
            Divider()
            stat("Volume") { Text("\(Format.number(workout.volume, maxDecimals: 0)) kg") }
        }
        .frame(maxWidth: .infinity)
    }

    private func stat(_ title: String, @ViewBuilder value: () -> some View) -> some View {
        VStack(spacing: 2) {
            value().font(.title3.bold())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Le minuteur de repos, en bas de l'écran.
private struct RestBar: View {
    @Environment(RestTimer.self) private var timer

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let remaining = timer.remaining(at: context.date)
            VStack(spacing: 8) {
                HStack {
                    Button { timer.adjust(by: -15) } label: { Text("−15").frame(width: 50) }
                    Spacer()
                    Text(Format.clock(remaining)).font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                    Spacer()
                    Button { timer.adjust(by: 15) } label: { Text("+15").frame(width: 50) }
                }
                .buttonStyle(.bordered)
                ProgressView(value: Double(timer.total - remaining), total: Double(max(timer.total, 1))).tint(.orange)
                Button("Passer le repos") { timer.stop() }.font(.footnote)
            }
            .padding()
            .background(.regularMaterial, in: .rect(cornerRadius: 20))
            .onChange(of: remaining == 0) { _, finished in
                if finished { timer.stop() }
            }
        }
        .sensoryFeedback(.success, trigger: timer.isRunning) { old, new in old && !new }
    }
}
