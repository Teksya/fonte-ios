import SwiftUI
import UserNotifications
import FonteKit

/// Les rappels : à quelle heure, et lesquels.
struct RemindersView: View {
    @State private var settings = ReminderSettings.load()
    @State private var denied = false

    var body: some View {
        Form {
            if denied {
                Section {
                    Label("Les notifications sont coupées pour Fonte. Active-les dans Réglages › Notifications › Fonte.", systemImage: "bell.slash")
                        .foregroundStyle(.orange)
                }
            }
            Section {
                ForEach($settings.meals) { $reminder in
                    HStack {
                        Toggle(isOn: $reminder.enabled) { Label(reminder.meal.label, systemImage: reminder.meal.symbol) }
                        if reminder.enabled {
                            DatePicker("", selection: $reminder.time.date, displayedComponents: .hourAndMinute).labelsHidden()
                        }
                    }
                }
            } header: {
                Text("Repas")
            } footer: {
                Text("Pas de rappel si le repas est déjà noté. Depuis la notification, « Noter » ouvre directement le bon repas.")
            }
            Section {
                Toggle("Protéines du soir", isOn: $settings.protein)
                if settings.protein {
                    DatePicker("Heure", selection: $settings.proteinTime.date, displayedComponents: .hourAndMinute)
                }
            } footer: {
                Text("Seulement s'il te manque au moins 20 g. Tu peux ajouter +20 g directement depuis la notification.")
            }
            Section {
                Toggle("Eau", isOn: $settings.water)
                if settings.water {
                    Stepper("De \(settings.waterFrom) h", value: $settings.waterFrom, in: 6...settings.waterTo)
                    Stepper("À \(settings.waterTo) h", value: $settings.waterTo, in: settings.waterFrom...23)
                }
            } footer: {
                Text("Toutes les 2 heures, jusqu'à ton objectif du jour. +25 cl ou +50 cl depuis la notification, sans ouvrir l'app.")
            }
            Section {
                Toggle("Pesée du matin", isOn: $settings.weighIn)
                if settings.weighIn {
                    DatePicker("Heure", selection: $settings.weighInTime.date, displayedComponents: .hourAndMinute)
                }
            } footer: {
                Text("Se peser chaque jour, à jeun, donne une tendance fiable (et une dépense réelle plus juste).")
            }
            Section {
                Toggle("Séance du jour", isOn: $settings.training)
                if settings.training {
                    DatePicker("Heure", selection: $settings.trainingTime.date, displayedComponents: .hourAndMinute)
                    HStack {
                        ForEach(weekdays, id: \.number) { day in
                            let on = settings.trainingDays.contains(day.number)
                            Button(day.letter) {
                                if on { settings.trainingDays.remove(day.number) } else { settings.trainingDays.insert(day.number) }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(on ? Color.orange : Color.secondary.opacity(0.15), in: .circle)
                            .foregroundStyle(on ? Color.white : Color.primary)
                            .buttonStyle(.plain)
                        }
                    }
                }
            } footer: {
                Text("Te rappelle la prochaine séance de ta rotation. « Démarrer » la lance depuis la notification.")
            }
        }
        .navigationTitle("Rappels")
        .onChange(of: settings) { _, value in
            value.save()
            Task { await ReminderService.refresh() }
        }
        .task {
            let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            denied = status == .denied
        }
    }

    /// Lundi d'abord (Calendar : 1 = dimanche).
    private var weekdays: [(number: Int, letter: String)] {
        [(2, "L"), (3, "M"), (4, "M"), (5, "J"), (6, "V"), (7, "S"), (1, "D")]
    }
}
