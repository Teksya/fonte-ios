import SwiftUI
import SwiftData
import Charts
import FonteKit

/// Le corps : pesées, tour de taille, et la courbe de poids avec sa tendance (moyenne sur 7 jours).
struct BodyView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \BodyMetric.date, order: .reverse) private var metrics: [BodyMetric]
    @State private var adding = false

    private var weights: [DayValue] {
        metrics.compactMap { m in m.weightKg.map { DayValue(day: m.date, value: $0) } }.sorted { $0.day < $1.day }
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
                if weights.count >= 2 {
                    Section("Poids") {
                        Chart {
                            ForEach(weights) { PointMark(x: .value("Jour", $0.day), y: .value("Poids", $0.value)).foregroundStyle(.secondary).symbolSize(15) }
                            ForEach(trend) { LineMark(x: .value("Jour", $0.day), y: .value("Tendance", $0.value)).foregroundStyle(.orange).interpolationMethod(.monotone) }
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(height: 200)
                        if let first = trend.first, let last = trend.last {
                            let delta = last.value - first.value
                            LabeledContent("Tendance", value: "\(delta >= 0 ? "+" : "")\(Format.number(delta, maxDecimals: 1)) kg")
                        }
                    }
                }
                Section("Mesures") {
                    if metrics.isEmpty { Text("Ajoute ta première pesée.").foregroundStyle(.secondary) }
                    ForEach(metrics) { metric in
                        HStack {
                            Text(metric.date.formatted(date: .abbreviated, time: .omitted))
                            Spacer()
                            if let w = metric.weightKg { Text(Format.kg(w)).bold() }
                            if let waist = metric.waistCm { Text("· \(Format.number(waist)) cm").foregroundStyle(.secondary) }
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets { context.delete(metrics[index]) }
                        try? context.save()
                    }
                }
            }
            .navigationTitle("Corps")
            .toolbar { Button { adding = true } label: { Image(systemName: "plus") } }
            .sheet(isPresented: $adding) { MetricEditor(last: metrics.first).presentationDetents([.medium]) }
        }
    }
}

private struct MetricEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let last: BodyMetric?
    @State private var date = Date.now
    @State private var weight: Double?
    @State private var waist: Double?

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                LabeledContent("Poids (kg)") {
                    TextField(last?.weightKg.map { Format.number($0) } ?? "75", value: $weight, format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                LabeledContent("Tour de taille (cm)") {
                    TextField("facultatif", value: $waist, format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
            }
            .navigationTitle("Nouvelle mesure")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        let metric = BodyMetric(date: date, weightKg: weight)
                        metric.waistCm = waist
                        context.insert(metric)
                        try? context.save()
                        dismiss()
                    }
                    .disabled(weight == nil && waist == nil)
                }
            }
        }
    }
}
