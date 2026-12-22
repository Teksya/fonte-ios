// Compte et planning, comme la page Réglages du site (sans l'IA, qui a son écran) : les jours et l'heure
// d'entraînement, l'objectif de protéines, le lien d'agenda (.ics), et la suppression du compte.
// Routes /api/ios/settings.
import SwiftUI

/// Ce que renvoie `GET /api/ios/settings` (et `PUT`, et « Nouveau lien »).
struct AccountSettings: Decodable {
    struct Account: Decodable {
        var name: String?
        var email: String
    }

    struct Schedule: Codable, Equatable {
        /// `mo` … `su`, dans l'ordre de la semaine.
        var days: [String]
        /// `HH:MM`, heure de Paris.
        var time: String
        /// En minutes.
        var duration: Int
    }

    struct Day: Decodable, Hashable {
        var value: String
        var label: String
    }

    struct ProteinGoal: Decodable {
        var grams: Double
        var custom: Bool
    }

    struct CalendarLink: Decodable {
        var url: String
        var webcal: String
        var online: Bool
    }

    var account: Account
    var schedule: Schedule
    var days: [Day]
    var proteinGoal: ProteinGoal
    var calendar: CalendarLink?
}

struct AccountSettingsView: View {
    @State private var settings: AccountSettings?
    @State private var days: Set<String> = []
    @State private var time = Date.now
    @State private var duration = 60
    @State private var autoProtein = true
    @State private var proteinGrams = 140
    @State private var saving = false
    @State private var renewing = false
    @State private var saved = false
    @State private var copied = false
    @State private var confirmRenew = false
    @State private var error: String?
    @State private var calendarError: String?
    @State private var accountDeleted = false

    private var sync: SyncService { SyncService.shared }

    var body: some View {
        Group {
            if accountDeleted {
                AccountDeletedMessage()
            } else if !sync.isConnected {
                ConnectAccountPrompt(message: "Ton planning, ton objectif de protéines et ton agenda sont rangés avec ton compte Fonte.")
            } else if let settings {
                form(settings)
            } else if let error {
                ContentUnavailableView {
                    Label("Réglages indisponibles", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Réessayer") { Task { await load() } }.glassButton()
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Compte et planning")
        .task { if sync.isConnected && settings == nil { await load() } }
        .confirmationDialog("Créer un nouveau lien ?", isPresented: $confirmRenew, titleVisibility: .visible) {
            Button("Nouveau lien", role: .destructive) { Task { await renewCalendar() } }
        } message: {
            Text("L'ancien lien cesse de marcher tout de suite : les agendas abonnés devront prendre le nouveau.")
        }
    }

    private func form(_ settings: AccountSettings) -> some View {
        Form {
            Section("Compte") {
                if let name = settings.account.name, !name.isEmpty { LabeledContent("Prénom", value: name) }
                LabeledContent("E-mail", value: settings.account.email)
            }

            Section {
                HStack(spacing: 6) {
                    ForEach(settings.days, id: \.value) { day in
                        let on = days.contains(day.value)
                        Button {
                            if on { days.remove(day.value) } else { days.insert(day.value) }
                        } label: {
                            Text(String(day.label.prefix(3)))
                                .font(.subheadline.weight(on ? .semibold : .regular))
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .foregroundStyle(on ? Color.white : Color.primary)
                                .background(on ? Color.fonteFill : Color(.tertiarySystemFill), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(day.label)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                DatePicker("Heure de début", selection: $time, displayedComponents: .hourAndMinute)
                Stepper(value: $duration, in: 15...240, step: 5) {
                    LabeledContent("Durée d'une séance", value: "\(duration) min")
                }
            } header: {
                Text("Planning")
            } footer: {
                Text("Heure de Paris. Le site place tes prochaines séances de la rotation sur ces jours, dans l'agenda abonné.")
            }

            Section {
                Toggle("Calcul automatique", isOn: $autoProtein)
                if autoProtein {
                    LabeledContent("Objectif", value: "\(Int(settings.proteinGoal.grams.rounded())) g par jour")
                } else {
                    Stepper(value: $proteinGrams, in: 20...400, step: 5) {
                        LabeledContent("Objectif", value: "\(proteinGrams) g par jour")
                    }
                }
            } header: {
                Text("Protéines")
            } footer: {
                Text("Automatique : 1,8 g par kg de ton dernier poids, selon ton objectif (120 g sans poids).")
            }

            Section {
                Button {
                    Task { await save() }
                } label: {
                    HStack {
                        Text(saved ? "Enregistré" : "Enregistrer")
                        if saving { Spacer(); ProgressView() }
                    }
                    .frame(maxWidth: .infinity)
                }
                .glassButton(prominent: true)
                .tint(.fonteFill)
                .disabled(saving)
                .listRowBackground(Color.clear)
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.footnote)
                }
            }

            if let calendar = settings.calendar {
                calendarSection(calendar)
            }

            Section {
                NavigationLink {
                    DeleteAccountView(email: settings.account.email) { accountDeleted = true }
                } label: {
                    Label("Supprimer mon compte", systemImage: "trash").foregroundStyle(.red)
                }
            } footer: {
                Text("Efface ton compte et tout ce qu'il contient sur le site. Les données de ce téléphone restent.")
            }
        }
        .refreshable { await load() }
        .onChange(of: days) { _, _ in saved = false }
        .onChange(of: time) { _, _ in saved = false }
        .onChange(of: duration) { _, _ in saved = false }
        .onChange(of: autoProtein) { _, _ in saved = false }
        .onChange(of: proteinGrams) { _, _ in saved = false }
    }

    private func calendarSection(_ calendar: AccountSettings.CalendarLink) -> some View {
        Section {
            Text(calendar.url).font(.footnote).textSelection(.enabled)
            if calendar.online, let webcal = URL(string: calendar.webcal) {
                Button {
                    Task { await subscribe(webcal) }
                } label: {
                    Label("S'abonner dans Calendrier", systemImage: "calendar.badge.plus")
                }
            }
            Button {
                UIPasteboard.general.string = calendar.url
                copied = true
            } label: {
                Label(copied ? "Lien copié" : "Copier le lien", systemImage: copied ? "checkmark" : "doc.on.doc")
            }
            Button(role: .destructive) { confirmRenew = true } label: {
                HStack {
                    Label("Nouveau lien", systemImage: "arrow.clockwise")
                    if renewing { Spacer(); ProgressView() }
                }
            }
            .disabled(renewing)
            if let calendarError {
                Label(calendarError, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.footnote)
            }
        } header: {
            Text("Agenda")
        } footer: {
            Text(calendar.online
                 ? "Tes séances dans ton agenda, mises à jour toutes les heures. Le lien donne accès à tes séances sans mot de passe : garde-le pour toi."
                 : "Le site n'est pas en HTTPS : ton agenda ne pourrait pas le joindre.")
        }
    }

    // MARK: - Heure

    private static func date(from text: String) -> Date {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        var components = Calendar.current.dateComponents([.year, .month, .day], from: .now)
        components.hour = parts.first ?? 18
        components.minute = parts.count > 1 ? parts[1] : 0
        return Calendar.current.date(from: components) ?? .now
    }

    private static func text(from date: Date) -> String {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0)
    }

    // MARK: - Site

    private func apply(_ settings: AccountSettings) {
        self.settings = settings
        days = Set(settings.schedule.days)
        time = Self.date(from: settings.schedule.time)
        duration = settings.schedule.duration
        autoProtein = !settings.proteinGoal.custom
        proteinGrams = Int(settings.proteinGoal.grams.rounded())
        copied = false
    }

    private func load() async {
        do {
            apply(try await FonteAPI.get("settings"))
            error = nil
            saved = false
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func save() async {
        struct Body: Encodable {
            let schedule: AccountSettings.Schedule
            /// `null` : le calcul du site.
            let proteinGoal: Int?

            enum CodingKeys: String, CodingKey { case schedule, proteinGoal }

            func encode(to encoder: Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(schedule, forKey: .schedule)
                // La clé doit être là, même vide : absente, le site garderait l'ancien objectif.
                if let proteinGoal { try container.encode(proteinGoal, forKey: .proteinGoal) } else { try container.encodeNil(forKey: .proteinGoal) }
            }
        }
        saving = true
        defer { saving = false }
        let order = settings?.days.map(\.value) ?? []
        let schedule = AccountSettings.Schedule(days: order.filter { days.contains($0) }, time: Self.text(from: time), duration: duration)
        do {
            apply(try await FonteAPI.send("PUT", "settings", body: Body(schedule: schedule, proteinGoal: autoProtein ? nil : proteinGrams)))
            error = nil
            saved = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func renewCalendar() async {
        renewing = true
        defer { renewing = false }
        do {
            let updated: AccountSettings = try await FonteAPI.send("POST", "settings/calendar")
            // Seul le lien change : on ne touche pas à ce qui est en cours de saisie.
            settings?.calendar = updated.calendar
            copied = false
            calendarError = nil
        } catch {
            calendarError = error.localizedDescription
        }
    }

    /// `webcal://` : iOS propose de s'abonner dans Calendrier.
    private func subscribe(_ url: URL) async {
        if await UIApplication.shared.open(url) {
            calendarError = nil
        } else {
            calendarError = "Calendrier ne s'est pas ouvert. Copie le lien et ajoute-le dans Réglages › Calendrier › Comptes."
        }
    }
}

/// Pas de compte connecté : ce qui en dépend ne peut pas marcher. Comme le coach.
struct ConnectAccountPrompt: View {
    let message: String

    var body: some View {
        ContentUnavailableView {
            Label("Connecte ton compte", systemImage: "person.crop.circle.badge.questionmark")
        } description: {
            Text(message)
        } actions: {
            NavigationLink("Compte Fonte") { AccountView() }.glassButton(prominent: true).tint(.fonteFill)
        }
    }
}
