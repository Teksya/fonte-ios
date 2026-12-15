import SwiftUI
import UIKit
import FonteKit

/// La séance en cours : un bloc par exercice, une ligne par série, le repos qui se lance quand on coche.
struct ActiveWorkoutView: View {
    @Environment(RestTimer.self) private var timer
    @Environment(HealthService.self) private var health
    let detail: WorkoutDetail

    @State private var picker: PickerMode?
    @State private var finishing = false
    @State private var confirmCancel = false
    @State private var editMode: EditMode = .inactive

    enum PickerMode: Identifiable {
        case add, replace(EntryDetail)
        var id: String {
            switch self {
            case .add: "add"
            case .replace(let e): "replace-\(e.entry.id ?? 0)"
            }
        }
    }

    private var service: WorkoutService { WorkoutService() }

    var body: some View {
        List {
            Section { WorkoutHeader(detail: detail, heartRate: health.liveHeartRate) }
            if editMode.isEditing {
                Section("Ordre des exercices") {
                    ForEach(detail.entries) { entry in
                        Label(entry.exercise.name, systemImage: "line.3.horizontal")
                    }
                    .onMove { source, destination in
                        var entries = detail.entries.map(\.entry)
                        entries.move(fromOffsets: source, toOffset: destination)
                        attempt { try service.reorder(entries) }
                    }
                }
            } else {
                ForEach(detail.entries) { entry in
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
        .navigationTitle(detail.workout.name)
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
                guard let exerciseId = exercise.id else { return }
                switch mode {
                case .add: attempt { try service.add(exerciseId: exerciseId, to: detail.workout.id!) }
                case .replace(let entry): attempt { try service.replace(entry, with: exerciseId) }
                }
            }
        }
        .sheet(isPresented: $finishing) { FinishSheet(detail: detail) }
        .confirmationDialog("Annuler la séance ?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Annuler la séance et ses séries", role: .destructive) {
                timer.endAll()
                health.stopLiveHeartRate()
                attempt { try service.cancel(detail.workout.id!) }
            }
        } message: {
            Text("Les séries notées seront perdues.")
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            health.startLiveHeartRate(since: detail.workout.startedAt)
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    /// Une série cochée : repos de l'exercice, sauf au milieu d'un superset (on enchaîne).
    private func checked(_ set: WorkoutSet, in entry: EntryDetail) {
        guard set.isDone else { timer.stop(); return }
        let entries = detail.entries
        var rest = entry.entry.restSeconds
        if let letter = entry.entry.superset, entries.filter({ $0.entry.superset == letter }).last?.id != entry.id { rest = 0 }
        if set.type == .warmup { rest = min(rest, 60) }
        guard rest > 0 else { timer.stop(); return }

        // La prochaine série à faire : dans le superset, puis dans l'exercice, puis dans les suivants.
        let index = entries.firstIndex { $0.id == entry.id } ?? 0
        let following = Array(entries[(index + 1)...]) + Array(entries[..<index])
        let sameSuperset = entry.entry.superset.map { letter in following.filter { $0.entry.superset == letter } } ?? []
        let next = (sameSuperset + [entry] + following).lazy.compactMap { e in
            e.sets.first { !$0.isDone && $0.id != set.id }.map { (e, $0) }
        }.first

        var label = "Dernière série faite"
        var target: String?
        if let next {
            let (e, s) = next
            let working = e.workingSets
            let number = (working.firstIndex { $0.id == s.id } ?? 0) + 1
            label = "\(e.exercise.name) · série \(number)/\(working.count)"
            target = Format.set(kind: e.kind, weight: s.weight, reps: s.reps)
        }
        timer.start(seconds: rest, workout: detail.workout, next: label, target: target)
    }
}

private struct WorkoutHeader: View {
    let detail: WorkoutDetail
    let heartRate: Double?

    var body: some View {
        HStack {
            stat("Durée") { Text(detail.workout.startedAt, style: .timer).monospacedDigit() }
            Divider()
            stat("Séries") { Text("\(detail.workingSetCount)") }
            Divider()
            stat("Volume") { Text("\(Format.number(detail.volume / 1000, maxDecimals: 1)) t") }
            if let heartRate {
                Divider()
                stat("BPM") {
                    Label("\(Int(heartRate))", systemImage: "heart.fill").labelStyle(.titleAndIcon).foregroundStyle(.pink)
                }
            }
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
