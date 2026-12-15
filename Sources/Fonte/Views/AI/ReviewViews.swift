import SwiftUI

/// « Bilan IA » d'une séance, comme sur le site : le coach la commente (progrès, records, ce qui a manqué, la suite).
struct WorkoutReviewSection: View {
    let workout: Workout
    @AppStorage("aiFeatures") private var aiFeatures = true
    @State private var text: String?
    @State private var facts: [ReviewText.Fact] = []
    @State private var working = false
    @State private var error: String?
    @State private var loaded = false

    var body: some View {
        if aiFeatures, SyncService.shared.isConnected {
            Section {
                ForEach(facts, id: \.self) { LabeledContent($0.label, value: $0.value) }
                if let text {
                    Text(LocalizedStringKey(text)).textSelection(.enabled)
                }
                Button {
                    Task { await run() }
                } label: {
                    HStack {
                        Label(text == nil ? "Bilan du coach" : "Refaire le bilan", systemImage: "sparkles")
                        Spacer()
                        if working { ProgressView() }
                    }
                }
                .disabled(working)
                if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            } header: {
                Text("Coach IA")
            }
            .task { await loadSaved() }
        }
    }

    /// Le bilan déjà fait, sans refaire travailler l'IA.
    private func loadSaved() async {
        guard !loaded else { return }
        loaded = true
        if let saved: ReviewText = try? await FonteAPI.get("workouts/\(workout.uuid.uuidString.lowercased())/review") {
            text = saved.text
            facts = saved.facts ?? []
        }
    }

    private func run() async {
        working = true
        error = nil
        defer { working = false }
        // La séance doit être sur le site avant que le coach la lise.
        await SyncService.shared.syncIfConnected()
        do {
            let review: ReviewText = try await FonteAPI.send("POST", "workouts/\(workout.uuid.uuidString.lowercased())/review")
            text = review.text
            facts = review.facts ?? []
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Le bilan de la semaine (fait tout seul le dimanche soir sur le site, ou à la demande).
struct WeeklyReviewSection: View {
    @AppStorage("aiFeatures") private var aiFeatures = true
    @State private var review: ReviewText?
    @State private var loaded = false
    @State private var working = false
    @State private var error: String?
    @State private var expanded = false

    var body: some View {
        if aiFeatures, SyncService.shared.isConnected {
            Section {
                if let review, let text = review.text {
                    Text(LocalizedStringKey(text))
                        .lineLimit(expanded ? nil : 6)
                        .textSelection(.enabled)
                    if !expanded { Button("Lire tout") { expanded = true }.font(.subheadline) }
                } else if loaded {
                    Text("Pas encore de bilan. Il se fait tout seul le dimanche soir.").foregroundStyle(.secondary)
                }
                Button {
                    Task { await generate() }
                } label: {
                    HStack {
                        Label("Générer maintenant", systemImage: "sparkles")
                        Spacer()
                        if working { ProgressView() }
                    }
                }
                .disabled(working)
                if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            } header: {
                Text("Bilan de la semaine")
            } footer: {
                if let date = FonteAPI.date(review?.createdAt) { Text("Fait le \(date.formatted(date: .abbreviated, time: .shortened)).") }
            }
            .task { await load() }
        }
    }

    private func load() async {
        guard !loaded else { return }
        defer { loaded = true }
        review = try? await FonteAPI.get("weekly-review") as ReviewText?
    }

    private func generate() async {
        working = true
        error = nil
        defer { working = false }
        await SyncService.shared.syncIfConnected()
        do {
            review = try await FonteAPI.send("POST", "weekly-review")
            expanded = true
        } catch {
            self.error = error.localizedDescription
        }
    }
}
