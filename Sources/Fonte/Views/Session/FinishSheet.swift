import SwiftUI
import SwiftData
import FonteKit

/// Fin de séance : le bilan (durée, séries, volume, records battus), une note, et on enregistre.
struct FinishSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(RestTimer.self) private var timer
    let workout: Workout
    @State private var notes = ""

    private var service: WorkoutService { WorkoutService(context: context) }

    var body: some View {
        let records = service.recordsBeaten(in: workout)
        let pending = workout.entries.flatMap(\.sets).filter { !$0.isDone }.count

        NavigationStack {
            List {
                Section {
                    LabeledContent("Durée", value: Format.duration(workout.duration))
                    LabeledContent("Séries de travail", value: "\(workout.workingSetCount)")
                    LabeledContent("Volume", value: "\(Format.number(workout.volume, maxDecimals: 0)) kg")
                }
                if !records.isEmpty {
                    Section("Records battus") {
                        ForEach(records, id: \.exercise) { record in
                            Label {
                                VStack(alignment: .leading) {
                                    Text(record.exercise).font(.headline)
                                    Text(record.kinds.map(\.label).joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "trophy.fill").foregroundStyle(.yellow)
                            }
                        }
                    }
                }
                Section {
                    TextField("Comment ça s'est passé ?", text: $notes, axis: .vertical).lineLimit(3...6)
                } footer: {
                    if pending > 0 { Text("\(pending) série\(pending > 1 ? "s" : "") non cochée\(pending > 1 ? "s" : "") ne sera pas enregistrée.") }
                }
            }
            .navigationTitle("Terminer la séance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Continuer") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        timer.endAll()
                        service.finish(workout, notes: notes)
                        dismiss()
                    }
                    .bold()
                }
            }
        }
    }
}
