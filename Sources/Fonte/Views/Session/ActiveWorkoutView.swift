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
    @State private var keypad: KeypadTarget?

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
    private var keypadOpen: Bool { keypad != nil && !editMode.isEditing }

    var body: some View {
        ScrollViewReader { proxy in
            list
                // La série ouverte dans le pavé reste visible au-dessus de lui.
                .onChange(of: keypad?.setId) { _, id in
                    guard let id else { return }
                    withAnimation { proxy.scrollTo(Optional(id), anchor: .center) }
                }
        }
    }

    private var list: some View {
        List {
            Section { WorkoutHeader(detail: detail, heartRate: health.liveHeartRate).cardRow() }
            if detail.workout.isDeload {
                Section {
                    Label {
                        Text("Semaine de décharge : charges −10 % et une série de moins, loin de l'échec. Cette séance ne compte pas pour la progression.")
                    } icon: {
                        Image(systemName: "leaf").foregroundStyle(.green)
                    }
                    .font(.footnote)
                }
            }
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
                    EntrySection(entry: entry, onCheck: { set in checked(set, in: entry) }, onReplace: { picker = .replace(entry) }, keypad: $keypad)
                }
            }
            Section {
                Button { picker = .add } label: { Label("Ajouter un exercice", systemImage: "plus.circle.fill") }
                Button("Annuler la séance", role: .destructive) { confirmCancel = true }
            }
        }
        .listSectionSpacing(.compact)
        .environment(\.editMode, $editMode)
        .navigationTitle(detail.workout.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { withAnimation { editMode = editMode.isEditing ? .inactive : .active } } label: {
                    if editMode.isEditing { Text("OK") } else { Label("Réordonner", systemImage: "arrow.up.arrow.down") }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Terminer") { finishing = true }.bold().glassButton(prominent: true).tint(.fonteFill)
            }
        }
        // Le pavé de saisie n'est pas une feuille : il est posé en bas de la séance, qui se raccourcit au-dessus.
        // Une feuille demandait parfois deux touches pour s'ouvrir (présentation refusée juste après une fermeture)
        // et pouvait passer en plein écran, pavé bloqué au milieu.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if timer.isRunning {
                    // Pavé ouvert : le repos passe en une ligne, pour laisser voir les séries.
                    Group {
                        if keypadOpen {
                            RestAccessory().padding(.vertical, 10).glassBackground(in: Capsule())
                        } else {
                            RestBar()
                        }
                    }
                    .padding(.horizontal).padding(.bottom, 6).transition(.move(edge: .bottom).combined(with: .opacity))
                }
                if let target = keypad, !editMode.isEditing {
                    if let entry = detail.entries.first(where: { $0.sets.contains { $0.id == target.setId } }) {
                        SetKeypad(entry: entry, target: $keypad, onCheck: { set in checked(set, in: entry) })
                            .padding(.bottom, 8)
                            .background {
                                UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous)
                                    .fill(.bar)
                                    .shadow(color: .black.opacity(0.12), radius: 12, y: -2)
                                    .ignoresSafeArea(edges: .bottom)
                            }
                            .transition(.move(edge: .bottom))
                    } else {
                        // La série a été supprimée pendant que le pavé était ouvert.
                        Color.clear.frame(height: 0).onAppear { keypad = nil }
                    }
                }
            }
            .animation(.snappy(duration: 0.25), value: keypad == nil)
        }
        .toolbar(keypadOpen ? .hidden : .visible, for: .tabBar)
        // Sur la séance, pas sur le bandeau : il disparaît à la fin du repos, avant d'avoir pu vibrer.
        .sensoryFeedback(.success, trigger: timer.isRunning) { old, new in old && !new }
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
        .onChange(of: finishing) { _, open in if open { keypad = nil } }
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
        guard set.isDone, let plan = detail.restPlan(after: set, in: entry) else { timer.stop(); return }
        timer.start(plan, workout: detail.workout)
    }
}

/// Le repos qui suit une série cochée, et la série d'après.
struct RestPlan {
    var seconds: Int
    var label: String
    var target: String?
    var nextSetId: Int64?
}

extension WorkoutDetail {
    /// Nil quand on enchaîne sans repos (milieu d'un superset).
    func restPlan(after set: WorkoutSet, in entry: EntryDetail) -> RestPlan? {
        var rest = entry.entry.restSeconds
        if let letter = entry.entry.superset, entries.filter({ $0.entry.superset == letter }).last?.id != entry.id { rest = 0 }
        if set.type == .warmup { rest = min(rest, 60) }
        guard rest > 0 else { return nil }

        // La prochaine série à faire : dans le superset, puis dans l'exercice, puis dans les suivants.
        let index = entries.firstIndex { $0.id == entry.id } ?? 0
        let following = Array(entries[(index + 1)...]) + Array(entries[..<index])
        let sameSuperset = entry.entry.superset.map { letter in following.filter { $0.entry.superset == letter } } ?? []
        let next = (sameSuperset + [entry] + following).lazy.compactMap { e in
            e.sets.first { !$0.isDone && $0.id != set.id }.map { (e, $0) }
        }.first

        var plan = RestPlan(seconds: rest, label: "Dernière série faite")
        if let next {
            let (e, s) = next
            let working = e.workingSets
            let number = (working.firstIndex { $0.id == s.id } ?? 0) + 1
            plan.label = "\(e.exercise.name) · série \(number)/\(working.count)"
            plan.target = Format.set(kind: e.kind, weight: s.weight, reps: s.reps)
            plan.nextSetId = s.id
        }
        return plan
    }
}

private struct WorkoutHeader: View {
    let detail: WorkoutDetail
    let heartRate: Double?

    var body: some View {
        HStack(spacing: 10) {
            stat("Durée", "timer") { Text(detail.workout.startedAt, style: .timer) }
            stat("Séries", "checklist") { Text("\(detail.workingSetCount)") }
            stat("Volume", "scalemass") { Text("\(Format.number(detail.volume / 1000, maxDecimals: 1)) t") }
            if let heartRate {
                stat("BPM", "heart.fill", tint: .pink) { Text("\(Int(heartRate))") }
            }
        }
    }

    private func stat(_ title: String, _ symbol: String, tint: Color = .fonte, @ViewBuilder value: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol).font(.caption.weight(.semibold)).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.7)
            value().font(.title3.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .cardBackground(cornerRadius: 18)
    }
}

/// Le minuteur de repos, qui flotte en bas de l'écran.
private struct RestBar: View {
    @Environment(RestTimer.self) private var timer

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let remaining = timer.remaining(at: context.date)
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    Button { timer.adjust(by: -15) } label: { Text("−15 s").monospacedDigit() }
                    VStack(spacing: 0) {
                        Text("Repos").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(Format.clock(remaining)).font(.system(.largeTitle, design: .rounded, weight: .bold)).monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                    }
                    .frame(maxWidth: .infinity)
                    Button { timer.adjust(by: 15) } label: { Text("+15 s").monospacedDigit() }
                }
                // Pas de verre sur du verre : des boutons simples dans le bandeau.
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                ProgressView(value: Double(timer.total - remaining), total: Double(max(timer.total, 1))).tint(.fonte)
                Button { timer.skip() } label: { Label("Passer le repos", systemImage: "forward.end.fill").font(.subheadline) }
                    .buttonStyle(.borderless)
            }
            .padding(16)
            .glassBackground(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
    }
}

/// Le repos en petit, sous les autres onglets et au-dessus du pavé de saisie : compte à rebours, série suivante, +15 s et Passer.
/// Toucher le bandeau ramène à la séance.
struct RestAccessory: View {
    @Environment(RestTimer.self) private var timer
    @Environment(AppRouter.self) private var router

    var body: some View {
        HStack(spacing: 10) {
            Button { router.tab = .session } label: {
                HStack(spacing: 8) {
                    Image(systemName: "timer").foregroundStyle(.fonte)
                    if let endsAt = timer.endsAt {
                        let now = Date.now
                        Text(timerInterval: now...max(endsAt, now), countsDown: true)
                            .font(.headline).monospacedDigit()
                            .fixedSize()
                    }
                    Text(timer.lastNext).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { timer.adjust(by: 15) } label: { Text("+15 s").font(.subheadline.weight(.semibold)).monospacedDigit() }
            Button { timer.skip() } label: { Image(systemName: "forward.end.fill") }
                .accessibilityLabel("Passer le repos")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 16)
    }
}
