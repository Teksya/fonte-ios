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
                let measured = BodyMetric.parts.compactMap { part -> (label: String, points: [DayValue])? in
                    let points = metrics.value.compactMap { m in m[keyPath: part.key].map { DayValue(day: m.date, value: $0) } }.sorted { $0.day < $1.day }
                    return points.isEmpty ? nil : (part.label, points)
                }
                if !measured.isEmpty {
                    Section {
                        ForEach(measured, id: \.label) { part in
                            NavigationLink { MeasurementChart(label: part.label, points: part.points) } label: {
                                LabeledContent(part.label) {
                                    HStack(spacing: 6) {
                                        if part.points.count > 1, let first = part.points.first, let last = part.points.last {
                                            let delta = last.value - first.value
                                            Text("\(delta >= 0 ? "+" : "−")\(Format.number(abs(delta), maxDecimals: 1))").font(.caption).foregroundStyle(.secondary)
                                        }
                                        Text("\(Format.number(part.points.last!.value)) cm").monospacedDigit()
                                    }
                                }
                            }
                        }
                    } header: {
                        Text("Mensurations")
                    } footer: {
                        Text("Dernière mesure, et l'écart depuis la première.")
                    }
                }
                Section {
                    NavigationLink { ProgressPhotosView() } label: { Label("Photos de progression", systemImage: "camera") }
                }
                Section("Mesures") {
                    if metrics.value.isEmpty { Text("Ajoute ta première pesée ou tes mensurations.").foregroundStyle(.secondary) }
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
                                    if metric.hasMeasurement { Image(systemName: "ruler").font(.caption).foregroundStyle(.secondary) }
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
    @State private var draft = BodyMetric(date: .now)
    @State private var notes = ""

    private func field(_ key: WritableKeyPath<BodyMetric, Double?>) -> Binding<Double?> {
        Binding(get: { draft[keyPath: key] }, set: { draft[keyPath: key] = $0 })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Date", selection: $draft.date, in: ...Date.now, displayedComponents: .date)
                    LabeledContent("Poids (kg)") {
                        TextField(lastWeight.map { Format.number($0) } ?? "75", value: $draft.weightKg, format: .number)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Masse grasse (%)") {
                        TextField("facultatif", value: $draft.bodyFat, format: .number)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                }
                Section {
                    ForEach(BodyMetric.parts, id: \.label) { part in
                        LabeledContent(part.label) {
                            TextField("cm", value: field(part.key), format: .number)
                                .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        }
                    }
                } header: {
                    Text("Mensurations (cm)")
                } footer: {
                    Text("Toutes facultatives. Mesure à jeun, au même endroit et du même côté à chaque fois : bras et avant-bras contractés, cuisse et mollet au plus large, taille au nombril.")
                }
                TextField("Note (facultatif)", text: $notes, axis: .vertical)
            }
            .navigationTitle(metric == nil ? "Nouvelle mesure" : "Mesure")
            .onAppear {
                guard let metric else { return }
                draft = metric; notes = metric.notes ?? ""
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        let note = notes.trimmingCharacters(in: .whitespacesAndNewlines)
                        var saved = draft
                        saved.notes = note.isEmpty ? nil : note
                        if metric != nil {
                            attempt { try AppDatabase.shared.writer.write { db in try saved.update(db) } }
                        } else {
                            attempt { try AppDatabase.shared.writer.write { db in try saved.insert(db) } }
                            if let weight = saved.weightKg { Task { await health.saveWeight(weight, at: saved.date) } }
                        }
                        dismiss()
                    }
                    .disabled(draft.weightKg == nil && draft.bodyFat == nil && !draft.hasMeasurement)
                }
            }
        }
    }
}

/// L'évolution d'une mensuration.
private struct MeasurementChart: View {
    let label: String
    let points: [DayValue]

    var body: some View {
        List {
            Section {
                Chart(points) { LineMark(x: .value("Jour", $0.day), y: .value(label, $0.value)).foregroundStyle(.fonte).symbol(.circle) }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 220)
            }
            Section("Mesures") {
                ForEach(points.reversed()) { point in
                    LabeledContent(point.day.formatted(date: .abbreviated, time: .omitted), value: "\(Format.number(point.value)) cm")
                }
            }
        }
        .navigationTitle(label)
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
