import SwiftUI
import Charts
import FonteKit

/// La courbe d'un exercice : la mesure (1RM estimé, charge, volume, répétitions) et la période au choix.
struct ExerciseTrendSection: View {
    enum Period: Int, CaseIterable, Identifiable {
        case quarter = 3, half = 6, year = 12, all = 0
        var id: Int { rawValue }

        var label: LocalizedStringKey {
            switch self {
            case .quarter: "3 mois"
            case .half: "6 mois"
            case .year: "1 an"
            case .all: "Tout"
            }
        }

        /// Le début de la période, nil pour tout l'historique.
        var start: Date? {
            self == .all ? nil : Calendar.current.date(byAdding: .month, value: -rawValue, to: .now)
        }
    }

    let kind: ExerciseKind
    let history: [DatedSet]
    @State private var chosen: ExerciseMeasure?
    @AppStorage("exerciseTrendPeriod") private var period: Period = .half

    var body: some View {
        // Une courbe demande deux jours au moins : les mesures qui n'en ont pas ne sont pas proposées.
        let curves = ExerciseMeasure.available(for: kind).compactMap { measure -> (measure: ExerciseMeasure, points: [DayValue])? in
            let points = ExerciseTrend.points(history, measure: measure, kind: kind).map { DayValue(day: $0.date, value: $0.value) }
            return points.count > 1 ? (measure, points) : nil
        }
        if let curve = curves.first(where: { $0.measure == chosen }) ?? curves.first {
            let points = curve.points.filter { point in period.start.map { point.day >= $0 } ?? true }
            Section {
                if curves.count > 1 {
                    Picker("Mesure", selection: Binding(get: { curve.measure }, set: { chosen = $0 })) {
                        ForEach(curves.map(\.measure)) { Text(label($0)).tag($0) }
                    }
                } else {
                    LabeledContent("Mesure", value: label(curve.measure))
                }
                Picker("Période", selection: $period) {
                    ForEach(Period.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                if let first = points.first, let last = points.last, points.count > 1 {
                    chart(points, name: label(curve.measure))
                    LabeledContent("Dernière séance", value: text(last.value, curve.measure))
                    LabeledContent("Sur la période", value: change(last.value - first.value, curve.measure))
                } else {
                    Text("Pas assez de séances sur cette période pour tracer une courbe.").foregroundStyle(.secondary)
                }
            } header: {
                Text("Progression")
            } footer: {
                if curve.measure == .volume {
                    Text("Le total de chaque jour, sans l'échauffement.")
                } else if kind == .assisted, curve.measure == .weight {
                    Text("L'aide la plus faible de chaque jour : moins il y en a, mieux c'est.")
                } else {
                    Text("La meilleure série de chaque jour, sans l'échauffement.")
                }
            }
        }
    }

    private func chart(_ points: [DayValue], name: String) -> some View {
        Chart(points) { point in
            LineMark(x: .value("Jour", point.day), y: .value(name, point.value)).interpolationMethod(.monotone)
            PointMark(x: .value("Jour", point.day), y: .value(name, point.value)).symbolSize(20)
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .foregroundStyle(.fonte)
        .frame(height: 200)
        .padding(.vertical, 4)
    }

    private func label(_ measure: ExerciseMeasure) -> String {
        switch (measure, kind) {
        case (.e1rm, _): String(localized: "1RM estimé")
        case (.weight, .assisted): String(localized: "Aide")
        case (.weight, .cardio): String(localized: "Distance")
        case (.weight, .bodyweight): String(localized: "Lest max")
        case (.weight, _): String(localized: "Charge max")
        case (.volume, _): String(localized: "Volume")
        case (.reps, .time), (.reps, .cardio): String(localized: "Durée")
        case (.reps, _): String(localized: "Répétitions")
        }
    }

    private func text(_ value: Double, _ measure: ExerciseMeasure) -> String {
        let number = Format.number(value, maxDecimals: measure == .volume || measure == .reps ? 0 : 1)
        return switch (measure, kind) {
        case (.reps, .time): "\(number) s"
        case (.reps, .cardio): "\(number) min"
        case (.reps, _): number
        case (.weight, .cardio): "\(number) km"
        default: "\(number) kg"
        }
    }

    private func change(_ diff: Double, _ measure: ExerciseMeasure) -> String {
        if abs(diff) < 0.05 { return String(localized: "Stable") }
        return (diff > 0 ? "+" : "−") + text(abs(diff), measure)
    }
}
