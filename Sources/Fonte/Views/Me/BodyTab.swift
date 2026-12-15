import SwiftUI
import Charts
import GRDB
import FonteKit

/// Corps : le poids et les mensurations (aussi lus et écrits dans Apple Santé).
struct BodyTab: View {
    @Environment(AppRouter.self) private var router
    @State private var metrics = LiveQuery<[BodyMetric]>([]) { db in
        try BodyMetric.order(sql: "date DESC").fetchAll(db)
    }
    @State private var adding = false
    @State private var editing: BodyMetric?

    private var weights: [DayValue] {
        metrics.value.compactMap { m in m.weightKg.map { DayValue(day: m.date, value: $0) } }.sorted { $0.day < $1.day }
    }

    /// Moyenne glissante sur 7 jours : lisse l'eau et le sel, montre la vraie tendance.
    private var trend: [DayValue] {
        weights.map { point in
            let window = weights.filter { $0.day <= point.day && $0.day > point.day.addingTimeInterval(-7 * 86_400) }
            return DayValue(day: point.day, value: window.map(\.value).reduce(0, +) / Double(window.count))
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let latest = metrics.value.first {
                    Section {
                        HStack(spacing: 10) {
                            StatTile(value: Format.kg(weights.last?.value), label: "dernier poids", symbol: "scalemass")
                            StatTile(value: metrics.value.first { $0.waistCm != nil }?.waistCm.map { "\(Format.number($0)) cm" } ?? "—",
                                     label: "tour de taille", symbol: "ruler")
                            StatTile(value: latest.date.formatted(.dateTime.day().month(.abbreviated)), label: "dernière mesure", symbol: "calendar")
                        }
                        .cardRow()
                    }
                }
                if weights.count >= 2 {
                    Section("Poids") {
                        Chart {
                            ForEach(weights) { PointMark(x: .value("Jour", $0.day), y: .value("Poids", $0.value)).foregroundStyle(.secondary).symbolSize(15) }
                            ForEach(trend) { LineMark(x: .value("Jour", $0.day), y: .value("Tendance", $0.value)).foregroundStyle(.fonte).interpolationMethod(.monotone) }
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(height: 200)
                        if let first = trend.first, let last = trend.last {
                            let delta = last.value - first.value
                            LabeledContent("Tendance", value: "\(delta >= 0 ? "+" : "")\(Format.number(delta, maxDecimals: 1)) kg")
                        }
                    }
                }
                Section {
                    NavigationLink { ProgressPhotosView() } label: { Label("Photos de progression", systemImage: "camera") }
                }
                Section("Mesures") {
                    if metrics.value.isEmpty { Text("Ajoute ta première pesée.").foregroundStyle(.secondary) }
                    ForEach(metrics.value.prefix(30)) { metric in
                        Button { editing = metric } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(metric.date.formatted(date: .abbreviated, time: .omitted))
                                    if metric.healthUUID != nil { Image(systemName: "heart.fill").font(.caption2).foregroundStyle(.pink) }
                                    Spacer()
                                    if let w = metric.weightKg { Text(Format.kg(w)).bold().monospacedDigit() }
                                    if let waist = metric.waistCm { Text("· \(Format.number(waist)) cm").foregroundStyle(.secondary).monospacedDigit() }
                                    if let fat = metric.bodyFat { Text("· \(Format.number(fat)) %").foregroundStyle(.secondary).monospacedDigit() }
                                }
                                if let notes = metric.notes, !notes.isEmpty {
                                    Text(notes).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                        }
                        .tint(.primary)
                    }
                    .onDelete { offsets in
                        let shown = Array(metrics.value.prefix(30))
                        for index in offsets {
                            let metric = shown[index]
                            attempt { _ = try AppDatabase.shared.writer.write { db in try metric.delete(db) } }
                        }
                    }
                }
            }
            .navigationTitle("Corps")
            .toolbar { Button { adding = true } label: { Label("Nouvelle mesure", systemImage: "plus") } }
            .sheet(isPresented: $adding) { MetricEditor(lastWeight: weights.last?.value).presentationDetents([.medium, .large]) }
            .sheet(item: $editing) { metric in MetricEditor(lastWeight: weights.last?.value, metric: metric).presentationDetents([.medium, .large]) }
            .onChange(of: router.addWeight, initial: true) { _, open in
                if open { adding = true; router.addWeight = false }
            }
        }
    }
}

private struct MetricEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(HealthService.self) private var health
    let lastWeight: Double?
    /// Une mesure déjà notée, à corriger (sinon une nouvelle).
    var metric: BodyMetric?
    @State private var date = Date.now
    @State private var weight: Double?
    @State private var waist: Double?
    @State private var bodyFat: Double?
    @State private var notes = ""

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                LabeledContent("Poids (kg)") {
                    TextField(lastWeight.map { Format.number($0) } ?? "75", value: $weight, format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                LabeledContent("Tour de taille (cm)") {
                    TextField("facultatif", value: $waist, format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                LabeledContent("Masse grasse (%)") {
                    TextField("facultatif", value: $bodyFat, format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                TextField("Note (facultatif)", text: $notes, axis: .vertical)
            }
            .navigationTitle(metric == nil ? "Nouvelle mesure" : "Mesure")
            .onAppear {
                guard let metric else { return }
                date = metric.date; weight = metric.weightKg; waist = metric.waistCm; bodyFat = metric.bodyFat; notes = metric.notes ?? ""
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        let note = notes.trimmingCharacters(in: .whitespacesAndNewlines)
                        if var existing = metric {
                            existing.date = date; existing.weightKg = weight; existing.waistCm = waist; existing.bodyFat = bodyFat
                            existing.notes = note.isEmpty ? nil : note
                            attempt { try AppDatabase.shared.writer.write { db in try existing.update(db) } }
                        } else {
                            var created = BodyMetric(date: date, weightKg: weight, waistCm: waist, bodyFat: bodyFat, notes: note.isEmpty ? nil : note)
                            attempt { try AppDatabase.shared.writer.write { db in try created.insert(db) } }
                            if let weight { Task { await health.saveWeight(weight, at: date) } }
                        }
                        dismiss()
                    }
                    .disabled(weight == nil && waist == nil && bodyFat == nil)
                }
            }
        }
    }
}

/// Le profil qui sert aux besoins nutritionnels.
struct ProfileForm: View {
    @Binding var profile: BodyProfile

    var body: some View {
        Form {
            Section {
                Picker("Objectif", selection: $profile.goal) {
                    Text("À choisir").tag(Goal?.none)
                    ForEach(Goal.allCases) { Text($0.label).tag(Optional($0)) }
                }
                Picker("Sexe", selection: $profile.sex) {
                    Text("Ne pas préciser").tag(Sex?.none)
                    ForEach([Sex.homme, .femme]) { Text($0.label).tag(Optional($0)) }
                }
                LabeledContent("Année de naissance") {
                    TextField("1995", value: $profile.birthYear, format: .number.grouping(.never)).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
                LabeledContent("Taille (cm)") {
                    TextField("178", value: $profile.heightCm, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
            } header: {
                Text("Toi")
            } footer: {
                Text("Ton poids vient de ta dernière pesée (onglet Corps ou Apple Santé).")
            }
            Section("Activité") {
                Picker("Hors salle", selection: $profile.activity) {
                    ForEach(DailyActivity.allCases) { Text($0.label).tag($0) }
                }
                Stepper("\(profile.trainingDaysPerWeek) séance\(profile.trainingDaysPerWeek > 1 ? "s" : "") par semaine", value: $profile.trainingDaysPerWeek, in: 0...7)
            }
            Section {
                LabeledContent("Calories (kcal)") {
                    TextField("calculées", value: $profile.kcalCustom, format: .number.grouping(.never)).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
                LabeledContent("Protéines (g)") {
                    TextField("calculées", value: $profile.proteinCustom, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
            } header: {
                Text("Objectifs à la main (facultatif)")
            } footer: {
                Text("Laisse vide pour que Fonte les calcule (Mifflin-St Jeor, ton activité et ton objectif).")
            }
        }
        .navigationTitle("Profil")
    }
}
