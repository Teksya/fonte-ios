import SwiftUI
import Charts
import GRDB
import FonteKit

/// Les progrès, en trois parties : le résumé (objectifs, semaine, journée), les muscles, et chaque exercice fait.
struct ProgressTab: View {
    @Environment(HealthService.self) private var health
    @Environment(\.scenePhase) private var scenePhase
    @State private var stalled = LiveQuery<[StalledExercise]>([]) { db in try Queries.stalledExercises(db) }
    @State private var figures = LiveQuery(DashboardFigures()) { db in try DashboardFigures.load(db) }
    @State private var today = ProgressTab.todayQuery()
    @State private var data = ProgressTab.weekQuery()
    @State private var page: Page = .summary

    private static func weekQuery() -> LiveQuery<(week: [WorkoutDetail], starts: [Date], exercises: [Exercise])> {
        LiveQuery(([], [], [])) { db in
            let since = Date.now.addingTimeInterval(-7 * 86_400)
            let week = try Workout.filter(sql: "endedAt IS NOT NULL AND startedAt > ?", arguments: [since]).fetchAll(db)
                .map { try Queries.detail(of: $0, db, withHints: false) }
            let starts = try Date.fetchAll(db, sql: "SELECT startedAt FROM workout WHERE endedAt IS NOT NULL")
            return (week, starts, try Queries.doneExercises(db))
        }
    }

    private static func todayQuery() -> LiveQuery<NutritionDay> {
        let key = Day.key()
        return LiveQuery(NutritionDay(day: key, entries: [], waterMl: 0)) { db in try NutritionDay.load(key, db) }
    }

    /// Semaines (lundi → dimanche) d'affilée avec au moins une séance, jusqu'à cette semaine (ou la précédente).
    private var streak: Int {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        let weeks = Set(data.value.starts.compactMap { calendar.dateInterval(of: .weekOfYear, for: $0)?.start })
        guard var cursor = calendar.dateInterval(of: .weekOfYear, for: .now)?.start else { return 0 }
        if !weeks.contains(cursor) { cursor = calendar.date(byAdding: .weekOfYear, value: -1, to: cursor) ?? cursor }
        var count = 0
        while weeks.contains(cursor) {
            count += 1
            cursor = calendar.date(byAdding: .weekOfYear, value: -1, to: cursor) ?? cursor
        }
        return count
    }

    /// « +3 vs les 7 jours d'avant », comme le site.
    static func change(_ now: Double, _ before: Double, unit: String = "") -> String {
        let diff = now - before
        if diff == 0 { return String(localized: "Comme les 7 jours d'avant") }
        return String(localized: "\((diff > 0 ? "+" : "−") + Format.number(abs(diff), maxDecimals: 0) + unit) vs 7 jours d'avant")
    }

    static func duration(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(String(format: "%02d", minutes % 60))"
    }

    static func weightChange(_ weights: [Double]) -> String {
        guard let last = weights.first else { return String(localized: "Aucune pesée enregistrée") }
        guard weights.count > 1 else { return String(localized: "Première pesée") }
        let diff = last - weights[1]
        if abs(diff) < 0.05 { return String(localized: "Comme la pesée précédente") }
        return String(localized: "\((diff > 0 ? "+" : "−") + Format.number(abs(diff), maxDecimals: 1)) kg vs pesée précédente")
    }

    /// Les trois parties de l'onglet.
    enum Page: String, CaseIterable, Identifiable {
        case summary, muscles, exercises
        var id: String { rawValue }

        var label: LocalizedStringKey {
            switch self {
            case .summary: "Résumé"
            case .muscles: "Muscles"
            case .exercises: "Exercices"
            }
        }
    }

    /// L'essentiel : l'historique, les objectifs, la semaine, la journée.
    @ViewBuilder private var summary: some View {
        let f = figures.value
        let week = data.value.week
        Section {
            NavigationLink { HistoryView() } label: {
                LabeledContent {
                    Text("\(data.value.starts.count)").monospacedDigit()
                } label: {
                    Label("Historique des séances", systemImage: "clock.arrow.circlepath")
                }
            }
            NavigationLink { MonthlyRecapView() } label: { Label("Bilan du mois", systemImage: "calendar") }
        }
        GoalsSection()
        Section("7 derniers jours") {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                StatTile(value: "\(week.count)", label: "séances", symbol: "figure.strengthtraining.traditional",
                         detail: Self.change(Double(f.week.workouts), Double(f.previous.workouts)))
                StatTile(value: "\(week.map(\.workingSetCount).reduce(0, +))", label: "séries de travail", symbol: "checklist",
                         detail: Self.change(Double(f.week.sets), Double(f.previous.sets)))
                StatTile(value: "\(Format.number(week.map(\.volume).reduce(0, +) / 1000, maxDecimals: 1)) t", label: "volume", symbol: "scalemass",
                         detail: Self.change(f.week.volume, f.previous.volume, unit: " kg"))
                StatTile(value: Self.duration(f.week.minutes), label: "temps d'entraînement", symbol: "timer",
                         detail: Self.change(Double(f.week.minutes), Double(f.previous.minutes), unit: " min"))
                StatTile(value: "\(streak)", label: streak > 1 ? "semaines d'affilée" : "semaine d'affilée", symbol: "flame.fill",
                         detail: streak == 0 ? String(localized: "Une séance cette semaine lance ta série") : nil)
                StatTile(value: "\(f.records.count)", label: "records, 30 jours", symbol: "trophy.fill", tint: .orange,
                         detail: String(localized: "Séries au-dessus de ton meilleur 1RM estimé"))
            }
            .cardRow()
        }
        WeeklyTrendSection().id(today.value.day)
        Section("Aujourd'hui") {
            let needs = Nutrition.needs(profile: ProfileStore.load(), weightKg: today.value.weight ?? f.weights.first)
            let protein = today.value.totals.protein
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                StatTile(value: needs.protein > 0 ? "\(Int(protein)) / \(Int(needs.protein)) g" : "\(Int(protein)) g",
                         label: "protéines", symbol: "fork.knife", tint: .pink,
                         detail: needs.protein <= 0 ? nil : protein >= needs.protein ? String(localized: "Objectif atteint") : String(localized: "Encore \(Int(needs.protein - protein)) g"))
                StatTile(value: f.weights.first.map { "\(Format.number($0, maxDecimals: 1)) kg" } ?? "—", label: "poids du corps", symbol: "scalemass.fill", tint: .teal,
                         detail: Self.weightChange(f.weights))
            }
            .cardRow()
        }
        if health.isAuthorized {
            Section("Aujourd'hui (Apple Santé)") {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                    StatTile(value: health.today.steps.map { Format.number($0, maxDecimals: 0) } ?? "—", label: "pas", symbol: "figure.walk", tint: .green)
                    StatTile(value: health.today.activeKcal.map { "\(Int($0))" } ?? "—", label: "kcal actives", symbol: "flame", tint: .red)
                    StatTile(value: health.today.restingHeartRate.map { "\(Int($0))" } ?? "—", label: "FC repos", symbol: "heart.fill", tint: .pink)
                }
                .cardRow()
            }
        }
        WeeklyReviewSection()
    }

    /// Les records, ce qui stagne, puis chaque exercice fait.
    @ViewBuilder private var exercises: some View {
        let f = figures.value
        if !f.yearRecords.isEmpty {
            Section {
                NavigationLink { YearRecordsView(records: f.yearRecords) } label: {
                    LabeledContent {
                        Text("\(f.yearRecords.count)").monospacedDigit()
                    } label: {
                        Label("Records de \(Date.now.formatted(.dateTime.year()))", systemImage: "trophy")
                    }
                }
            }
        }
        if !f.records.isEmpty {
            Section("Records, 30 derniers jours") {
                ForEach(f.records.prefix(5)) { record in
                    NavigationLink { ExerciseDetailView(exercise: record.exercise) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.exercise.name)
                                Text("\(Format.kg(record.weight)) × \(record.reps)").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(Format.kg(record.e1rm)).monospacedDigit()
                                Text(record.date.formatted(.dateTime.day().month(.twoDigits))).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        if !stalled.value.isEmpty {
            Section {
                ForEach(stalled.value) { row in
                    NavigationLink { ExerciseDetailView(exercise: row.exercise) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.exercise.name)
                            Text("1RM estimé : \(Format.kg(row.recent)) sur les 3 dernières séances, record \(Format.kg(row.best))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Label("Stagnation", systemImage: "pause.circle")
            } footer: {
                Text("Pas de nouveau record sur les 3 dernières séances. Essaie une semaine de décharge (−10 % de charge), une autre fourchette de répétitions, ou une variante de l'exercice.")
            }
        }
        Section("Exercices") {
            if data.value.exercises.isEmpty { Text("Termine une séance pour voir tes courbes.").foregroundStyle(.secondary) }
            ForEach(data.value.exercises) { exercise in
                NavigationLink { ExerciseDetailView(exercise: exercise) } label: { ExerciseRow(exercise: exercise) }
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Picker("Affichage", selection: $page) {
                    ForEach(Page.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                switch page {
                case .summary: summary
                case .muscles:
                    MuscleBodySection()
                    StrengthSection()
                case .exercises: exercises
                }
            }
            .navigationTitle("Progrès")
            .refreshable { await health.refreshToday() }
            .task { await health.refreshToday() }
            // L'app restée ouverte depuis hier : « Aujourd'hui » et les 7 derniers jours repartent de la bonne date.
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active, today.value.day != Day.key() else { return }
                today = Self.todayQuery()
                data = Self.weekQuery()
                figures = LiveQuery(DashboardFigures()) { db in try DashboardFigures.load(db) }
            }
        }
    }
}

/// Les records de l'année : le meilleur de chaque exercice (1RM estimé), et combien de fois il a progressé.
struct YearRecordsView: View {
    let records: [RecentRecord]

    var body: some View {
        let byExercise = Dictionary(grouping: records, by: \.exercise.id)
        let best = byExercise.values.compactMap { $0.max { $0.e1rm < $1.e1rm } }.sorted { $0.e1rm > $1.e1rm }
        List {
            Section {
                ForEach(best) { record in
                    let count = byExercise[record.exercise.id]?.count ?? 1
                    NavigationLink { ExerciseDetailView(exercise: record.exercise) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.exercise.name)
                                Text("\(Format.kg(record.weight)) × \(record.reps) · \(count) record\(count > 1 ? "s" : "") cette année")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(Format.kg(record.e1rm)).monospacedDigit()
                                Text(record.date.formatted(.dateTime.day().month(.abbreviated))).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } footer: {
                Text("\(records.count) série\(records.count > 1 ? "s" : "") au-dessus de ton meilleur 1RM estimé depuis le 1er janvier. Pour chaque exercice, la meilleure.")
            }
        }
        .navigationTitle("Records de \(Date.now.formatted(.dateTime.year()))")
    }
}

/// Le niveau de force (débutant → élite) sur les grands mouvements à la barre, d'après le 1RM estimé et le poids du corps.
struct StrengthSection: View {
    @State private var data = LiveQuery<(lifts: [(name: String, oneRepMax: Double)], bodyWeight: Double?)>(([], nil)) { db in
        let lifts = try Strength.lifts.compactMap { lift -> (name: String, oneRepMax: Double)? in
            guard let id = try Int64.fetchOne(db, sql: "SELECT id FROM exercise WHERE name = ?", arguments: [lift.exercise]) else { return nil }
            let best = PersonalRecords(sets: try Queries.history(exerciseId: id, db)).e1rm
            return best > 0 ? (lift.exercise, best) : nil
        }
        let weight = try Double.fetchOne(db, sql: "SELECT weightKg FROM bodyMetric WHERE weightKg IS NOT NULL ORDER BY date DESC LIMIT 1")
        return (lifts, weight)
    }

    var body: some View {
        let value = data.value
        if !value.lifts.isEmpty {
            let sex = ProfileStore.load().sex
            Section {
                if let bodyWeight = value.bodyWeight {
                    ForEach(value.lifts, id: \.name) { item in
                        if let lift = Strength.lifts.first(where: { $0.exercise == item.name }),
                           let result = Strength.level(lift, oneRepMax: item.oneRepMax, bodyWeight: bodyWeight, sex: sex) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(item.name)
                                    Spacer()
                                    Text(result.level.label).bold().foregroundStyle(.fonte)
                                }
                                ProgressView(value: result.progress)
                                Text(detail(result, oneRepMax: item.oneRepMax)).font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } else {
                    Text("Note ton poids (onglet Corps) pour situer ta force.").foregroundStyle(.secondary)
                }
            } header: {
                Label("Niveau de force", systemImage: "chart.bar.fill")
            } footer: {
                Text("1RM estimé divisé par ton poids, comparé à des standards publiés pour des adultes\(sex == .femme ? " (femmes)" : sex == .homme ? " (hommes)" : ", seuils des hommes faute de sexe précisé dans ton profil"). Un repère, pas une note.")
            }
        }
    }

    private func detail(_ result: Strength.Result, oneRepMax: Double) -> String {
        let ratio = String(localized: "1RM \(Format.kg(oneRepMax)), \(Format.number(result.ratio, maxDecimals: 2)) × ton poids")
        guard let next = result.next else { return ratio }
        return String(localized: "\(ratio) · \(next.level.label) à \(Format.kg(next.oneRepMax))")
    }
}
