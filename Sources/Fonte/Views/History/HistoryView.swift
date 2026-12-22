import SwiftUI
import GRDB
import FonteKit

/// L'historique : les séances terminées, par mois (ouvert depuis Progrès).
struct HistoryView: View {
    @State private var workouts = LiveQuery<[WorkoutDetail]>([]) { db in
        try Queries.finishedWorkouts(db).map { try Queries.detail(of: $0, db, withHints: false) }
    }
    @State private var search = ""
    @State private var addingPast = false
    @State private var created: Int64?
    @AppStorage("historyCalendar") private var asCalendar = false

    /// La recherche porte sur le nom de la séance, ses exercices et ses notes.
    private var shown: [WorkoutDetail] {
        let words = Foods.words(search)
        guard !words.isEmpty else { return workouts.value }
        return workouts.value.filter { detail in
            let text = Foods.searchable(([detail.workout.name, detail.workout.notes ?? ""] + detail.entries.map(\.exercise.name)).joined(separator: " "))
            return words.allSatisfy { text.contains($0) }
        }
    }

    @ViewBuilder private var list: some View {
        let months = Dictionary(grouping: shown) {
            Calendar.current.dateInterval(of: .month, for: $0.workout.startedAt)?.start ?? $0.workout.startedAt
        }
        ForEach(months.keys.sorted(by: >), id: \.self) { month in
            Section(month.formatted(.dateTime.month(.wide).year())) {
                ForEach(months[month] ?? []) { detail in
                    NavigationLink { WorkoutDetailView(detail: detail) } label: { WorkoutRow(detail: detail) }
                }
            }
        }
    }

    var body: some View {
        List {
            Picker("Affichage", selection: $asCalendar) {
                Text("Liste").tag(false)
                Text("Calendrier").tag(true)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            if asCalendar {
                WorkoutCalendarView(workouts: shown)
            } else {
                list
            }
        }
        .navigationTitle("Historique")
        .searchable(text: $search, prompt: "Séance, exercice, note")
        .toolbar {
            Button { addingPast = true } label: { Label("Noter une séance passée", systemImage: "plus") }
        }
        .sheet(isPresented: $addingPast) { PastWorkoutSheet { id in created = id } }
        .navigationDestination(item: $created) { id in WorkoutEditView(workoutId: id) }
        .overlay {
            if workouts.value.isEmpty {
                ContentUnavailableView("Pas encore de séance", systemImage: "figure.strengthtraining.traditional",
                                       description: Text("Tes séances terminées apparaîtront ici. Une séance faite sans l'app ? Ajoute-la avec +."))
            } else if shown.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
    }
}

struct WorkoutRow: View {
    let detail: WorkoutDetail

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // Le jour du mois dans une pastille, comme un calendrier.
            VStack(spacing: 0) {
                Text(detail.workout.startedAt.formatted(.dateTime.weekday(.abbreviated))).font(.caption2.weight(.semibold)).textCase(.uppercase).foregroundStyle(.fonte)
                Text(detail.workout.startedAt.formatted(.dateTime.day())).font(.title3.bold()).monospacedDigit()
            }
            .frame(minWidth: 44)
            .padding(.vertical, 6)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(detail.workout.name).font(.headline)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { stats }
                    VStack(alignment: .leading, spacing: 2) { stats }
                }
                .font(.caption).foregroundStyle(.secondary)
                Text(detail.entries.map(\.exercise.name).joined(separator: ", ")).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var stats: some View {
        Label(Format.duration(detail.workout.duration), systemImage: "timer")
        Label("\(detail.workingSetCount) séries", systemImage: "checklist")
        Label("\(Format.number(detail.volume, maxDecimals: 0)) kg", systemImage: "scalemass")
        if let bpm = detail.workout.avgHeartRate {
            Label("\(Int(bpm))", systemImage: "heart.fill").foregroundStyle(.pink)
        }
    }
}

struct WorkoutDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var live: LiveQuery<WorkoutDetail?>
    private let initial: WorkoutDetail
    @State private var confirmDelete = false
    @State private var newRoutineId: Int64?
    @State private var showNewRoutine = false

    init(detail: WorkoutDetail) {
        initial = detail
        let id = detail.workout.id
        _live = State(initialValue: LiveQuery(detail) { db in
            guard let workout = try Workout.fetchOne(db, key: id) else { return nil }
            return try Queries.detail(of: workout, db, withHints: false)
        })
    }

    /// La séance à jour (après une modification), ou telle qu'on l'a ouverte.
    private var detail: WorkoutDetail { live.value ?? initial }

    var body: some View {
        List {
            Section {
                LabeledContent("Date", value: detail.workout.startedAt.formatted(date: .long, time: .shortened))
                LabeledContent("Durée", value: Format.duration(detail.workout.duration))
                LabeledContent("Volume", value: "\(Format.number(detail.volume, maxDecimals: 0)) kg")
                if let avg = detail.workout.avgHeartRate {
                    LabeledContent("Fréquence cardiaque", value: "\(Int(avg)) bpm en moyenne\(detail.workout.maxHeartRate.map { ", \(Int($0)) max" } ?? "")")
                }
                if let kcal = detail.workout.activeKcal { LabeledContent("Calories actives", value: "\(Int(kcal)) kcal") }
                if let notes = detail.workout.notes { Text(notes).foregroundStyle(.secondary) }
            }
            ForEach(detail.entries) { entry in
                Section(entry.exercise.name) {
                    ForEach(Array(entry.doneSets.enumerated()), id: \.element.id) { index, set in
                        HStack {
                            Text(set.type.badge ?? "\(index + 1)").foregroundStyle(set.type == .normal ? Color.secondary : Color.orange).frame(width: 28, alignment: .leading)
                            Text(Format.set(kind: entry.kind, weight: set.weight, reps: set.reps))
                            if let rpe = set.rpe { Text("@\(Format.number(rpe))").font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            if let bpm = set.heartRate { Text("\(Int(bpm)) bpm").font(.caption).foregroundStyle(.pink) }
                            if entry.kind.hasOneRepMax, let w = set.weight, let r = set.reps, set.type.isWorking {
                                Text("1RM \(Format.number(Training.e1rm(weight: w, reps: r)))").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            WorkoutReviewSection(workout: detail.workout)
            Section {
                Button {
                    attempt {
                        newRoutineId = try WorkoutService().createRoutine(from: detail)
                        showNewRoutine = newRoutineId != nil
                    }
                } label: {
                    Label("En faire une séance type", systemImage: "square.on.square")
                }
                .disabled(detail.entries.allSatisfy { $0.doneSets.isEmpty })
            } footer: {
                Text("Ses exercices, séries, repos et supersets deviennent une séance type, à la fin de ta rotation. Tu peux ensuite la modifier.")
            }
            Section {
                Button("Supprimer la séance", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle(detail.workout.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            NavigationLink { WorkoutEditView(workoutId: detail.workout.id!) } label: { Text("Modifier") }
        }
        .navigationDestination(isPresented: $showNewRoutine) {
            if let newRoutineId { RoutineEditor(routineId: newRoutineId) }
        }
        .confirmationDialog("Supprimer cette séance ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                attempt { try WorkoutService().delete(workoutId: detail.workout.id!) }
                dismiss()
            }
        } message: {
            Text("Ses séries disparaissent aussi des records et des courbes. Elle reste dans Apple Santé.")
        }
    }
}
