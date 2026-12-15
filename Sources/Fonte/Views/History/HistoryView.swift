import SwiftUI
import GRDB
import FonteKit

/// L'historique : les séances terminées, par mois.
struct HistoryView: View {
    @State private var workouts = LiveQuery<[WorkoutDetail]>([]) { db in
        try Queries.finishedWorkouts(db).map { try Queries.detail(of: $0, db, withHints: false) }
    }

    var body: some View {
        NavigationStack {
            List {
                if workouts.value.isEmpty {
                    ContentUnavailableView("Pas encore de séance", systemImage: "figure.strengthtraining.traditional",
                                           description: Text("Tes séances terminées apparaîtront ici."))
                }
                let months = Dictionary(grouping: workouts.value) {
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
            .navigationTitle("Historique")
        }
    }
}

struct WorkoutRow: View {
    let detail: WorkoutDetail

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(detail.workout.name).font(.headline)
                Spacer()
                Text(detail.workout.startedAt.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 4) {
                Text("\(Format.duration(detail.workout.duration)) · \(detail.workingSetCount) séries · \(Format.number(detail.volume, maxDecimals: 0)) kg")
                if let bpm = detail.workout.avgHeartRate { Text("· \(Int(bpm)) bpm").foregroundStyle(.pink) }
            }
            .font(.caption).foregroundStyle(.secondary)
            Text(detail.entries.map(\.exercise.name).joined(separator: ", ")).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
        }
    }
}

struct WorkoutDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let detail: WorkoutDetail
    @State private var confirmDelete = false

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
            Section {
                Button("Supprimer la séance", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle(detail.workout.name)
        .navigationBarTitleDisplayMode(.inline)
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
