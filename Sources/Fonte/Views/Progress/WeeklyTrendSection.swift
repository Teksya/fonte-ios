import SwiftUI
import Charts
import GRDB
import FonteKit

/// Les 12 dernières semaines, en séances, séries ou volume, avec l'objectif de séances du profil.
struct WeeklyTrendSection: View {
    enum Measure: String, CaseIterable, Identifiable {
        case workouts, sets, volume
        var id: String { rawValue }

        var label: String {
            switch self {
            case .workouts: String(localized: "Séances")
            case .sets: String(localized: "Séries")
            case .volume: String(localized: "Volume")
            }
        }

        func value(_ week: TrainingWeek) -> Double {
            switch self {
            case .workouts: Double(week.workouts)
            case .sets: Double(week.sets)
            case .volume: week.volume / 1000
            }
        }

        func text(_ value: Double) -> String {
            switch self {
            case .workouts, .sets: Format.number(value, maxDecimals: 1)
            case .volume: "\(Format.number(value, maxDecimals: 1)) t"
            }
        }
    }

    @State private var weeks = LiveQuery<[TrainingWeek]>([]) { db in try Queries.trainingWeeks(12, db) }
    @AppStorage("trendMeasure") private var measure: Measure = .workouts
    /// Lu pour que la vue se redessine quand l'objectif change dans le profil.
    @AppStorage("bodyProfile") private var profileData: Data?

    var body: some View {
        let _ = profileData
        // Rien à montrer tant qu'une seule semaine a des séances.
        let trained = weeks.value.filter { $0.workouts > 0 }
        if trained.count > 1 {
            let goal = ProfileStore.load().trainingDaysPerWeek
            let average = trained.map { measure.value($0) }.reduce(0, +) / Double(trained.count)
            Section {
                Picker("Mesure", selection: $measure) {
                    ForEach(Measure.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                chart(goal: measure == .workouts && goal > 0 ? goal : nil)
                LabeledContent("Moyenne (semaines avec séance)", value: measure.text(average))
            } header: {
                Text("12 dernières semaines")
            } footer: {
                if measure == .workouts, goal > 0 { Text("En pointillés : ton objectif, réglé dans ton profil.") }
            }
        }
    }

    private func chart(goal: Int?) -> some View {
        Chart {
            ForEach(weeks.value) { week in
                BarMark(x: .value("Semaine", week.start, unit: .weekOfYear), y: .value(measure.label, measure.value(week)))
                    .foregroundStyle(Color.fonte.gradient)
                    .cornerRadius(4)
            }
            if let goal {
                RuleMark(y: .value("Objectif", Double(goal))).foregroundStyle(.secondary).lineStyle(StrokeStyle(dash: [4, 4]))
            }
        }
        .chartXAxis { AxisMarks(values: .stride(by: .month)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated)) } }
        .frame(height: 170)
        .padding(.vertical, 4)
    }
}

/// Où tu en es cette semaine : séances faites sur l'objectif du profil (onglet Séance).
struct WeekGoalRow: View {
    @State private var starts = LiveQuery<[Date]>([]) { db in
        try Date.fetchAll(db, sql: "SELECT startedAt FROM workout WHERE endedAt IS NOT NULL ORDER BY startedAt DESC LIMIT 30")
    }
    /// Lu pour que la vue se redessine quand l'objectif change dans le profil.
    @AppStorage("bodyProfile") private var profileData: Data?

    var body: some View {
        let _ = profileData
        let goal = ProfileStore.load().trainingDaysPerWeek
        if goal > 0, let monday = TrainingWeek.start(of: .now) {
            let done = starts.value.filter { $0 >= monday }.count
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Cette semaine")
                    Spacer()
                    if done >= goal {
                        Label("\(done) sur \(goal)", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Text("\(done) sur \(goal)").foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline.weight(.medium)).monospacedDigit()
                ProgressView(value: Double(min(done, goal)), total: Double(goal)).tint(done >= goal ? .green : .fonte)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Séances cette semaine : \(done) sur \(goal)")
        }
    }
}
