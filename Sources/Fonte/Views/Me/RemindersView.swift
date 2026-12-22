import SwiftUI
import UserNotifications
import FonteKit

/// Les rappels : une liste libre. On en ajoute, on en supprime, on change le titre, le texte, l'heure, les jours.
struct RemindersView: View {
    @State private var reminders = ReminderStore.load()
    @State private var editing: Reminder?
    @State private var denied = false
    @State private var confirmReset = false

    var body: some View {
        List {
            if denied {
                Section {
                    Label("Les notifications sont coupées pour Fonte. Active-les dans Réglages › Notifications › Fonte.", systemImage: "bell.slash")
                        .foregroundStyle(.fonte)
                }
            }
            Section {
                ForEach($reminders) { $reminder in
                    HStack {
                        Button { editing = reminder } label: {
                            HStack(spacing: 12) {
                                Image(systemName: reminder.kind.symbol).foregroundStyle(.fonte).frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(reminder.displayTitle)
                                    Text(reminder.summary).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.borderless)
                        .tint(.primary)
                        Spacer()
                        Toggle(reminder.displayTitle, isOn: $reminder.enabled).labelsHidden()
                    }
                }
                .onDelete { reminders.remove(atOffsets: $0) }
                .onMove { reminders.move(fromOffsets: $0, toOffset: $1) }
            } footer: {
                Text("Touche un rappel pour le modifier, glisse vers la gauche pour le supprimer.")
            }
            Section {
                Menu {
                    ForEach(Reminder.Kind.allCases) { kind in
                        Button { editing = newReminder(kind) } label: { Label(kind.label, systemImage: kind.symbol) }
                    }
                } label: {
                    Label("Ajouter un rappel", systemImage: "plus.circle.fill")
                }
                Button("Remettre les rappels de départ", role: .destructive) { confirmReset = true }
                    .confirmationDialog("Remettre les rappels de départ ?", isPresented: $confirmReset, titleVisibility: .visible) {
                        Button("Remettre les rappels de départ", role: .destructive) { reminders = Reminder.defaults }
                    } message: {
                        Text("Tes rappels ajoutés ou modifiés seront perdus.")
                    }
            }
        }
        .navigationTitle("Rappels")
        .toolbar { EditButton() }
        .sheet(item: $editing) { reminder in
            ReminderEditor(reminder: reminder) { saved in
                if let index = reminders.firstIndex(where: { $0.id == saved.id }) { reminders[index] = saved } else { reminders.append(saved) }
            } delete: { id in
                reminders.removeAll { $0.id == id }
            }
        }
        .onChange(of: reminders) { _, value in
            ReminderStore.save(value)
            Task { await ReminderService.refresh() }
        }
        .task {
            denied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
        }
    }

    private func newReminder(_ kind: Reminder.Kind) -> Reminder {
        switch kind {
        case .meal: Reminder(kind: .meal, meal: .collation, time: .init(hour: 16, minute: 30))
        case .water: Reminder(kind: .water, time: .init(hour: 10, minute: 0), everyHours: 2, until: 18)
        case .weighIn: Reminder(kind: .weighIn, time: .init(hour: 7, minute: 15))
        case .protein: Reminder(kind: .protein, time: .init(hour: 20, minute: 30))
        case .training: Reminder(kind: .training, time: .init(hour: 18, minute: 0), days: [2, 4, 6])
        case .custom: Reminder(kind: .custom, title: "", time: .init(hour: 9, minute: 0))
        }
    }
}

/// Modifier un rappel : type, repas, titre et texte à soi, heure, répétition, jours.
private struct ReminderEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var reminder: Reminder
    var save: (Reminder) -> Void
    var delete: (UUID) -> Void

    private let weekdays: [(number: Int, letter: String)] = [(2, "L"), (3, "M"), (4, "M"), (5, "J"), (6, "V"), (7, "S"), (1, "D")]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $reminder.kind) {
                        ForEach(Reminder.Kind.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                    }
                    if reminder.kind == .meal {
                        Picker("Repas", selection: Binding(get: { reminder.meal ?? .dejeuner }, set: { reminder.meal = $0 })) {
                            ForEach(Meal.allCases) { Text($0.label).tag($0) }
                        }
                    }
                } footer: {
                    if let rule = reminder.kind.smartRule { Text(rule) }
                }
                Section {
                    TextField(reminder.kind == .custom ? "Titre (ex. Créatine)" : "Titre (vide : \(reminder.displayTitle))", text: $reminder.title)
                    TextField(reminder.kind == .custom ? "Texte (ex. 5 g avec le petit-déj)" : "Texte (vide : celui de Fonte)", text: $reminder.message, axis: .vertical)
                } header: {
                    Text("Ce que dit la notification")
                } footer: {
                    if reminder.kind != .custom { Text("Laisse vide pour garder le texte de Fonte, souvent calculé (ce qu'il te manque, ta séance…).") }
                }
                Section("Quand") {
                    DatePicker(reminder.everyHours == nil ? "Heure" : "À partir de", selection: $reminder.time.date, displayedComponents: .hourAndMinute)
                    Toggle("Répéter dans la journée", isOn: Binding(get: { reminder.everyHours != nil }, set: { reminder.everyHours = $0 ? 2 : nil }))
                    if let every = reminder.everyHours {
                        Stepper("Toutes les \(every) h", value: Binding(get: { every }, set: { reminder.everyHours = $0 }), in: 1...6)
                        Stepper("Jusqu'à \(reminder.until) h", value: $reminder.until, in: reminder.time.hour...23)
                    }
                    HStack {
                        ForEach(weekdays, id: \.number) { day in
                            let on = reminder.days.isEmpty || reminder.days.contains(day.number)
                            Button(day.letter) { toggle(day.number) }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(on ? Color.fonteFill : Color.secondary.opacity(0.15), in: .circle)
                                .foregroundStyle(on ? Color.white : Color.primary)
                                .buttonStyle(.plain)
                                .accessibilityLabel(Calendar.current.weekdaySymbols[(day.number - 1) % 7])
                                .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    Text(reminder.daysLabel.prefix(1).uppercased() + reminder.daysLabel.dropFirst()).font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Toggle("Activé", isOn: $reminder.enabled)
                    Button("Supprimer ce rappel", role: .destructive) {
                        delete(reminder.id)
                        dismiss()
                    }
                }
            }
            .navigationTitle(reminder.displayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") {
                        save(reminder)
                        dismiss()
                    }
                    .disabled(reminder.kind == .custom && reminder.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onChange(of: reminder.kind) { _, kind in
                if kind == .meal, reminder.meal == nil { reminder.meal = Meal.at(reminder.time.date) }
            }
        }
    }

    /// Tous les jours = ensemble vide. Décocher un jour le retire ; ne garder aucun jour n'est pas permis.
    private func toggle(_ day: Int) {
        var days = reminder.days.isEmpty ? Set(1...7) : reminder.days
        if days.contains(day) { if days.count > 1 { days.remove(day) } } else { days.insert(day) }
        reminder.days = days.count == 7 ? [] : days
    }
}
