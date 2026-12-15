import SwiftUI
import SwiftData
import FonteKit

/// L'historique : les séances terminées, par mois.
struct HistoryView: View {
    @Query(filter: #Predicate<Workout> { $0.endedAt != nil }, sort: \Workout.startedAt, order: .reverse) private var workouts: [Workout]

    var body: some View {
        NavigationStack {
            List {
                if workouts.isEmpty {
                    ContentUnavailableView("Pas encore de séance", systemImage: "figure.strengthtraining.traditional",
                                           description: Text("Tes séances terminées apparaîtront ici."))
                }
                let months = Dictionary(grouping: workouts) { Calendar.current.dateInterval(of: .month, for: $0.startedAt)?.start ?? $0.startedAt }
                ForEach(months.keys.sorted(by: >), id: \.self) { month in
                    Section(month.formatted(.dateTime.month(.wide).year())) {
                        ForEach(months[month] ?? []) { workout in
                            NavigationLink { WorkoutDetailView(workout: workout) } label: { WorkoutRow(workout: workout) }
                        }
                    }
                }
            }
            .navigationTitle("Historique")
        }
    }
}

struct WorkoutRow: View {
    let workout: Workout

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(workout.name).font(.headline)
                Spacer()
                Text(workout.startedAt.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).font(.caption).foregroundStyle(.secondary)
            }
            Text("\(Format.duration(workout.duration)) · \(workout.workingSetCount) séries · \(Format.number(workout.volume, maxDecimals: 0)) kg")
                .font(.caption).foregroundStyle(.secondary)
            Text(workout.orderedEntries.compactMap { $0.exercise?.name }.joined(separator: ", "))
                .font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
        }
    }
}

struct WorkoutDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var workout: Workout
    @State private var confirmDelete = false

    var body: some View {
        List {
            Section {
                LabeledContent("Date", value: workout.startedAt.formatted(date: .long, time: .shortened))
                LabeledContent("Durée", value: Format.duration(workout.duration))
                LabeledContent("Volume", value: "\(Format.number(workout.volume, maxDecimals: 0)) kg")
                if let notes = workout.notes { Text(notes).foregroundStyle(.secondary) }
            }
            ForEach(workout.orderedEntries) { entry in
                Section(entry.exercise?.name ?? "?") {
                    ForEach(Array(entry.doneSets.enumerated()), id: \.element.persistentModelID) { index, set in
                        HStack {
                            Text(set.type.badge ?? "\(index + 1)").foregroundStyle(set.type == .normal ? Color.secondary : Color.orange).frame(width: 28, alignment: .leading)
                            Text(Format.set(kind: entry.kind, weight: set.weight, reps: set.reps))
                            if let rpe = set.rpe { Text("@\(Format.number(rpe))").font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            if entry.kind.hasOneRepMax, let w = set.weight, let r = set.reps, set.type.isWorking {
                                Text("1RM \(Format.number(Training.e1rm(weight: w, reps: r)))").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            Section {
                Button("Supprimer la séance", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle(workout.name)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Supprimer cette séance ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                context.delete(workout)
                try? context.save()
                dismiss()
            }
        } message: {
            Text("Ses séries disparaissent aussi des records et des courbes.")
        }
    }
}
