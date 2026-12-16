import SwiftUI
import Charts
import FonteKit

/// La semaine : calories et protéines jour par jour face aux objectifs, et la dépense réelle mesurée.
struct NutritionWeekView: View {
    @Environment(\.dismiss) private var dismiss
    let profile: BodyProfile

    @State private var totals: [String: Macros] = [:]
    @State private var estimate: AdaptiveEstimate?
    @State private var weight: Double?
    @State private var loggedDays = 0

    private struct Bar: Identifiable {
        let day: Date
        let kcal: Double
        let protein: Double
        var id: Date { day }
    }

    private var bars: [Bar] {
        (0..<7).reversed().compactMap { offset in
            guard let date = Calendar.current.date(byAdding: .day, value: -offset, to: Calendar.current.startOfDay(for: .now)) else { return nil }
            let m = totals[Day.key(date)] ?? Macros()
            return Bar(day: date, kcal: m.kcal, protein: m.protein)
        }
    }

    var body: some View {
        let needs = Nutrition.needs(profile: profile, weightKg: weight)
        let logged = bars.filter { $0.kcal > 0 }
        NavigationStack {
            List {
                Section("Calories, 7 jours") {
                    Chart {
                        ForEach(bars) { bar in
                            BarMark(x: .value("Jour", bar.day, unit: .day), y: .value("kcal", bar.kcal))
                                .foregroundStyle(Color.fonte.gradient)
                        }
                        if let kcal = needs.kcal {
                            RuleMark(y: .value("Objectif", kcal)).foregroundStyle(.secondary).lineStyle(StrokeStyle(dash: [4, 4]))
                        }
                    }
                    .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                    .frame(height: 180)
                    if !logged.isEmpty {
                        LabeledContent("Moyenne (jours notés)", value: "\(Int(logged.map(\.kcal).reduce(0, +) / Double(logged.count))) kcal")
                    }
                }
                Section("Protéines, 7 jours") {
                    Chart {
                        ForEach(bars) { bar in
                            BarMark(x: .value("Jour", bar.day, unit: .day), y: .value("g", bar.protein))
                                .foregroundStyle(bar.protein >= needs.protein ? Color.green : Color.pink)
                        }
                        RuleMark(y: .value("Objectif", needs.protein)).foregroundStyle(.secondary).lineStyle(StrokeStyle(dash: [4, 4]))
                    }
                    .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                    .frame(height: 160)
                    let reached = bars.filter { $0.protein >= needs.protein }.count
                    LabeledContent("Objectif atteint", value: "\(reached) jour\(reached > 1 ? "s" : "") sur 7")
                }
                Section {
                    if let estimate {
                        LabeledContent("Ta dépense réelle", value: String(localized: "\(Int(estimate.maintenance)) kcal / jour"))
                        LabeledContent("Tu manges en moyenne", value: "\(Int(estimate.averageIntake)) kcal")
                        LabeledContent("Ton poids bouge de", value: String(localized: "\(estimate.weeklyChange >= 0 ? "+" : "")\(Format.number(estimate.weeklyChange)) kg / semaine"))
                        if let formula = needs.maintenance {
                            let gap = estimate.maintenance - formula
                            Group {
                                if gap >= 0 {
                                    Text("La formule disait \(Int(formula)) kcal : tu dépenses \(Int(gap)) kcal de plus que prévu. Tu peux mettre tes calories à la main dans ton profil.")
                                } else {
                                    Text("La formule disait \(Int(formula)) kcal : tu dépenses \(Int(-gap)) kcal de moins que prévu. Tu peux mettre tes calories à la main dans ton profil.")
                                }
                            }
                            .font(.footnote).foregroundStyle(.secondary)
                        }
                    } else {
                        Group {
                            if loggedDays > 1 {
                                Text("Note tes repas et pèse-toi pendant 2 à 3 semaines : Fonte calculera ta vraie dépense à partir de ce que tu manges et de l'évolution de ton poids. Pour l'instant : \(loggedDays) jours notés sur les 21 derniers.")
                            } else {
                                Text("Note tes repas et pèse-toi pendant 2 à 3 semaines : Fonte calculera ta vraie dépense à partir de ce que tu manges et de l'évolution de ton poids. Pour l'instant : \(loggedDays) jour noté sur les 21 derniers.")
                            }
                        }
                        .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Dépense réelle (3 semaines)")
                } footer: {
                    Text("Moyenne mangée, corrigée de la tendance du poids (7 700 kcal par kg). Plus juste que les formules après quelques semaines.")
                }
            }
            .navigationTitle("Ma semaine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("OK") { dismiss() } }
            .task {
                guard let history = try? NutritionService().history(days: 21) else { return }
                totals = history.totals
                weight = history.weighIns.max { $0.date < $1.date }?.kg
                loggedDays = history.intakes.filter { $0.kcal > 800 }.count
                estimate = Adaptive.estimate(intakes: history.intakes, weighIns: history.weighIns)
            }
        }
    }
}
