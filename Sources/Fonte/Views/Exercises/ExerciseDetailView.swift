import SwiftUI
import Charts
import GRDB
import FonteKit

/// Un exercice : photo, niveau, consignes, records, courbe du 1RM estimé, dernières séances.
struct ExerciseDetailView: View {
    @State private var data: LiveQuery<(exercise: Exercise, history: [DatedSet])>
    @State private var editing = false

    init(exercise: Exercise) {
        let id = exercise.id ?? 0
        _data = State(initialValue: LiveQuery<(exercise: Exercise, history: [DatedSet])>((exercise, [])) { db in
            (try Exercise.fetchOne(db, key: id) ?? exercise, try Queries.history(exerciseId: id, db))
        })
    }

    var body: some View {
        let exercise = data.value.exercise
        let history = data.value.history
        let records = PersonalRecords(sets: history)
        // Meilleur 1RM estimé de chaque jour.
        let points = Dictionary(grouping: history.filter { $0.type.isWorking }) { Calendar.current.startOfDay(for: $0.date) }
            .map { day, sets in DayValue(day: day, value: sets.map { Training.e1rm(weight: $0.weight ?? 0, reps: $0.reps ?? 0) }.max() ?? 0) }
            .filter { $0.value > 0 }
            .sorted { $0.day < $1.day }
        let days = Dictionary(grouping: history) { Calendar.current.startOfDay(for: $0.date) }.sorted { $0.key > $1.key }.prefix(10)

        List {
            if exercise.isArchived {
                Section {
                    Label("Archivé : il n'est plus proposé dans les séances. Son historique reste.", systemImage: "archivebox")
                        .foregroundStyle(.secondary)
                    Button("Restaurer") { setArchived(exercise, false) }
                }
            }
            Section {
                if let url = exercise.imageURL {
                    AsyncImage(url: url) { $0.resizable().scaledToFit() } placeholder: { ProgressView() }
                        .frame(maxWidth: .infinity, minHeight: 160)
                }
                LabeledContent("Muscle", value: exercise.muscle.label)
                LabeledContent("Matériel", value: exercise.equipment.label)
                LabeledContent("Niveau", value: exercise.level.label)
                LabeledContent("Fourchette", value: "\(exercise.repMin)–\(exercise.repMax) \(exercise.kind.columns.reps)")
            }
            if exercise.howtoText != nil || exercise.notes != nil {
                Section("Consignes") {
                    if let howto = exercise.howtoText { Text(howto) }
                    if let notes = exercise.notes { Label(notes, systemImage: "pin.fill").foregroundStyle(.fonte) }
                }
            }
            if exercise.kind.hasOneRepMax, records.e1rm > 0 {
                Section("Records") {
                    LabeledContent("1RM estimé", value: Format.kg(records.e1rm))
                    LabeledContent("Charge max", value: Format.kg(records.weight))
                    LabeledContent("Meilleure série", value: "\(Format.number(records.setVolume, maxDecimals: 0)) kg")
                    DisclosureGroup("Charge max par nombre de reps") {
                        ForEach(records.byReps.keys.sorted(), id: \.self) { reps in
                            LabeledContent("\(reps) rep\(reps > 1 ? "s" : "")", value: Format.kg(records.byReps[reps]))
                        }
                    }
                }
            }
            if points.count >= 2 {
                Section("1RM estimé") {
                    Chart(points) { point in
                        LineMark(x: .value("Jour", point.day), y: .value("1RM", point.value)).interpolationMethod(.monotone)
                        PointMark(x: .value("Jour", point.day), y: .value("1RM", point.value)).symbolSize(20)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .foregroundStyle(.fonte)
                    .frame(height: 200)
                }
            }
            Section("Dernières séances") {
                if days.isEmpty { Text("Pas encore fait.").foregroundStyle(.secondary) }
                ForEach(Array(days), id: \.key) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.key.formatted(date: .abbreviated, time: .omitted)).font(.subheadline.bold())
                        Text(item.value.map { set in (set.type.badge.map { "\($0) " } ?? "") + Format.set(kind: exercise.kind, weight: set.weight, reps: set.reps) }
                            .joined(separator: "  ·  "))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(exercise.name)
        .toolbar {
            Menu {
                Button { editing = true } label: { Label("Modifier", systemImage: "pencil") }
                if exercise.isArchived {
                    Button { setArchived(exercise, false) } label: { Label("Restaurer", systemImage: "arrow.uturn.left") }
                } else {
                    Button { setArchived(exercise, true) } label: { Label("Archiver", systemImage: "archivebox") }
                }
            } label: {
                Label("Options", systemImage: "ellipsis.circle")
            }
        }
        .sheet(isPresented: $editing) { NavigationStack { ExerciseEditor(exercise: exercise) } }
    }

    private func setArchived(_ exercise: Exercise, _ archived: Bool) {
        var updated = exercise
        updated.isArchived = archived
        attempt { try WorkoutService().save(updated) }
    }
}

/// Une valeur par jour, pour les courbes.
struct DayValue: Identifiable {
    let day: Date
    let value: Double
    var id: Date { day }
}
