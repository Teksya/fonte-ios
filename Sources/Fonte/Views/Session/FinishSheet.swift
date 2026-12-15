import SwiftUI
import FonteKit

/// Fin de séance : le bilan (durée, séries, volume, records battus), une note, puis l'enregistrement
/// (et dans Apple Santé : la séance, et la fréquence cardiaque de la montre relue pour chaque série).
struct FinishSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(RestTimer.self) private var timer
    @Environment(HealthService.self) private var health
    let detail: WorkoutDetail
    @State private var notes = ""

    private var service: WorkoutService { WorkoutService() }

    var body: some View {
        let records = (try? service.recordsBeaten(in: detail)) ?? []
        let pending = detail.entries.flatMap(\.sets).filter { !$0.isDone }.count

        NavigationStack {
            List {
                Section {
                    HStack(spacing: 10) {
                        StatTile(value: Format.duration(detail.workout.duration), label: "durée", symbol: "timer")
                        StatTile(value: "\(detail.workingSetCount)", label: "séries de travail", symbol: "checklist")
                        StatTile(value: "\(Format.number(detail.volume, maxDecimals: 0)) kg", label: "volume", symbol: "scalemass")
                    }
                    .cardRow()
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
                    VStack(alignment: .leading, spacing: 4) {
                        if pending > 0 { Text("\(pending) série\(pending > 1 ? "s" : "") non cochée\(pending > 1 ? "s" : "") ne sera pas enregistrée.") }
                        if health.isAuthorized { Text("La séance sera aussi enregistrée dans Apple Santé.") }
                    }
                }
            }
            .navigationTitle("Terminer la séance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Continuer") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { save() }.bold()
                }
            }
        }
    }

    private func save() {
        timer.endAll()
        health.stopLiveHeartRate()
        let doneSets = detail.doneSets.map { (id: $0.1.id!, doneAt: $0.1.doneAt ?? .now) }
        let volume = detail.volume
        guard let workout = try? service.finish(detail.workout.id!, notes: notes) else { dismiss(); return }
        dismiss()
        Task { await health.record(workout: workout, sets: doneSets, volume: volume) }
    }
}
