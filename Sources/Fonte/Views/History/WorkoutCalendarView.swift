import SwiftUI
import FonteKit

/// « Tes séances » du site : un mois en grille, chaque jour d'entraînement marqué ; toucher un jour montre ses séances.
struct WorkoutCalendarView: View {
    let workouts: [WorkoutDetail]
    @State private var month = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now
    @State private var day: Date?

    private var calendar: Calendar { Self.calendar }

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        calendar.firstWeekday = 2
        return calendar
    }

    /// Séances par jour (début du jour).
    private var byDay: [Date: [WorkoutDetail]] {
        Dictionary(grouping: workouts) { calendar.startOfDay(for: $0.workout.startedAt) }
    }

    /// Les cases du mois, lundi d'abord ; nil pour les cases vides du début.
    static func cells(of month: Date) -> [Date?] {
        guard let range = calendar.range(of: .day, in: .month, for: month) else { return [] }
        let weekday = calendar.component(.weekday, from: month)
        let lead = (weekday - calendar.firstWeekday + 7) % 7
        let days = range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: month) }
        return Array(repeating: nil, count: lead) + days.map { Optional($0) }
    }

    var body: some View {
        let byDay = byDay
        let inMonth = workouts.filter { calendar.isDate($0.workout.startedAt, equalTo: month, toGranularity: .month) }
        Section {
            HStack {
                Button { move(-1) } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("Mois précédent")
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year()).capitalized).font(.headline)
                Spacer()
                Button { move(1) } label: { Image(systemName: "chevron.right") }
                    .accessibilityLabel("Mois suivant")
                    .disabled(calendar.isDate(month, equalTo: .now, toGranularity: .month))
            }
            .buttonStyle(.borderless)

            let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
            LazyVGrid(columns: columns, spacing: 6) {
                // Initiales des jours, lundi d'abord, dans la langue de l'app.
                let initials = calendar.veryShortStandaloneWeekdaySymbols
                ForEach(0..<7, id: \.self) { index in
                    Text(verbatim: initials[(index + 1) % 7]).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                }
                ForEach(Array(Self.cells(of: month).enumerated()), id: \.offset) { _, date in
                    if let date {
                        let count = byDay[date]?.count ?? 0
                        let isToday = calendar.isDateInToday(date)
                        let isSelected = day.map { calendar.isDate($0, inSameDayAs: date) } ?? false
                        Button {
                            day = isSelected ? nil : date
                        } label: {
                            VStack(spacing: 2) {
                                Text("\(calendar.component(.day, from: date))")
                                    .font(.callout.weight(count > 0 ? .bold : .regular))
                                    .foregroundStyle(count > 0 ? Color.white : isToday ? Color.fonte : Color.primary)
                                    .frame(width: 34, height: 34)
                                    .background {
                                        if count > 0 { Circle().fill(Color.fonteFill) }
                                        else if isToday { Circle().stroke(Color.fonte, lineWidth: 1.5) }
                                    }
                                    .overlay {
                                        if isSelected { Circle().stroke(Color.primary, lineWidth: 2).padding(-3) }
                                    }
                                Circle().fill(count > 1 ? Color.fonte : .clear).frame(width: 4, height: 4)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(count == 0)
                        .accessibilityLabel("\(date.formatted(date: .complete, time: .omitted)), \(count) séance\(count > 1 ? "s" : "")")
                    } else {
                        Color.clear.frame(height: 40)
                    }
                }
            }
        } footer: {
            Text("\(inMonth.count) séance\(inMonth.count > 1 ? "s" : "") ce mois-ci, \(Self.duration(inMonth)) d'entraînement.")
        }

        if let day, let list = byDay[day] {
            Section(day.formatted(.dateTime.weekday(.wide).day().month(.wide))) {
                ForEach(list) { detail in
                    NavigationLink { WorkoutDetailView(detail: detail) } label: { WorkoutRow(detail: detail) }
                }
            }
        }
    }

    private func move(_ months: Int) {
        if let next = calendar.date(byAdding: .month, value: months, to: month) { month = next; day = nil }
    }

    static func duration(_ list: [WorkoutDetail]) -> String {
        let minutes = Int(list.reduce(0) { $0 + $1.workout.duration } / 60)
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(String(format: "%02d", minutes % 60))"
    }
}
