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
    @State private var shareImage: Image?
    @State private var saveError: String?

    private var service: WorkoutService { WorkoutService() }

    var body: some View {
        let records = (try? service.recordsBeaten(in: detail)) ?? []
        let pending = detail.entries.flatMap(\.sets).filter { !$0.isDone }.count

        NavigationStack {
            List {
                if detail.doneSets.isEmpty {
                    Section {
                        Label("Aucune série cochée : il n'y a rien à enregistrer. Continue la séance et coche tes séries, ou annule-la depuis l'écran de séance.",
                              systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }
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
                                    Text(record.labels.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "trophy.fill").foregroundStyle(.yellow)
                            }
                        }
                    }
                }
                if let shareImage {
                    Section {
                        ShareLink(item: shareImage, preview: SharePreview(detail.workout.name, image: shareImage)) {
                            Label("Partager le bilan en image", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                Section {
                    TextField("Comment ça s'est passé ?", text: $notes, axis: .vertical).lineLimit(3...6)
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if pending == 1 {
                            Text("1 série non cochée ne sera pas enregistrée.")
                        } else if pending > 1 {
                            Text("\(pending) séries non cochées ne seront pas enregistrées.")
                        }
                        if health.isAuthorized { Text("La séance sera aussi enregistrée dans Apple Santé.") }
                    }
                }
            }
            .task { shareImage = renderShareImage(records: records) }
            .navigationTitle("Terminer la séance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Continuer") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { save() }.bold().disabled(detail.doneSets.isEmpty)
                }
            }
            .alert("Séance non enregistrée", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "")
            }
        }
    }

    /// L'image à partager (Messages, Instagram…), rendue une fois à l'ouverture.
    private func renderShareImage(records: [(exercise: String, labels: [String])]) -> Image? {
        let renderer = ImageRenderer(content: WorkoutShareCard(detail: detail, records: records))
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }

    /// Le repos et le cœur en direct ne s'arrêtent qu'une fois la séance enregistrée : en cas d'échec, elle continue.
    private func save() {
        let doneSets = detail.doneSets.map { (id: $0.1.id!, doneAt: $0.1.doneAt ?? .now) }
        let volume = detail.volume
        let finished: Workout?
        do {
            finished = try service.finish(detail.workout.id!, notes: notes)
        } catch {
            saveError = error.localizedDescription
            return
        }
        timer.endAll()
        health.stopLiveHeartRate()
        dismiss()
        guard let workout = finished else { return }
        Task { await health.record(workout: workout, sets: doneSets, volume: volume) }
    }
}

/// Le bilan d'une séance en carte, pour l'image partagée : séance, chiffres, exercices et records battus.
struct WorkoutShareCard: View {
    let detail: WorkoutDetail
    let records: [(exercise: String, labels: [String])]

    var body: some View {
        let entries = detail.entries.filter { !$0.doneSets.isEmpty }
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("FONTE").font(.caption.weight(.heavy)).tracking(2).foregroundStyle(.white.opacity(0.7))
                Text(detail.workout.name).font(.title.bold())
                Text(detail.workout.startedAt.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.subheadline).foregroundStyle(.white.opacity(0.8))
            }
            HStack(spacing: 0) {
                figure(Format.duration(detail.workout.duration), "durée")
                figure("\(detail.workingSetCount)", "séries")
                figure("\(Format.number(detail.volume, maxDecimals: 0)) kg", "volume")
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(entries.prefix(8)) { entry in
                    HStack {
                        Text(entry.exercise.name).lineLimit(1)
                        Spacer()
                        Text(best(entry)).monospacedDigit().foregroundStyle(.white.opacity(0.8))
                    }
                    .font(.subheadline)
                }
                if entries.count > 8 {
                    Text("et \(entries.count - 8) autre\(entries.count - 8 > 1 ? "s" : "")").font(.caption).foregroundStyle(.white.opacity(0.7))
                }
            }
            if !records.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label("\(records.count) record\(records.count > 1 ? "s" : "") battu\(records.count > 1 ? "s" : "")", systemImage: "trophy.fill")
                        .font(.headline).foregroundStyle(.yellow)
                    ForEach(records.prefix(4), id: \.exercise) { record in
                        Text("\(record.exercise) · \(record.labels.joined(separator: ", "))").font(.caption).lineLimit(1)
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(width: 360, alignment: .leading)
        .background(LinearGradient(colors: [.fonteFill, .fonteFill.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private func figure(_ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title3.bold()).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// La meilleure série de travail (« 80 kg × 8 »), ou le nombre de séries quand il n'y a pas de charge.
    private func best(_ entry: EntryDetail) -> String {
        let working = entry.doneSets.filter { $0.type.isWorking }
        if entry.kind.hasOneRepMax, let top = working.max(by: { ($0.weight ?? 0) < ($1.weight ?? 0) }), let weight = top.weight, weight > 0 {
            return "\(Format.kg(weight)) × \(top.reps ?? 0)"
        }
        return "\(working.count) série\(working.count > 1 ? "s" : "")"
    }
}
