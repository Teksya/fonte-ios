import SwiftUI

/// Réglages de l'IA, comme la page Réglages du site : activer ou couper l'IA du compte, demander l'accès,
/// ce qui a été utilisé aujourd'hui. Plus un réglage du téléphone : montrer ou cacher les fonctions IA.
struct AISettingsView: View {
    @AppStorage("aiFeatures") private var aiFeatures = true
    @State private var status: AIStatus?
    @State private var loading = false
    @State private var error: String?

    private var sync: SyncService { SyncService.shared }

    var body: some View {
        Form {
            Section {
                Toggle("Fonctions IA dans l'app", isOn: $aiFeatures)
            } footer: {
                Text("Montre ou cache le coach, l'estimation des repas, le plan de repas et les bilans. Les chiffres de référence (1RM, charges proposées, besoins) viennent toujours du calcul, jamais de l'IA.")
            }
            if !sync.isConnected {
                Section {
                    NavigationLink { AccountView() } label: { Label("Connecter mon compte Fonte", systemImage: "person.crop.circle.badge.checkmark") }
                } footer: {
                    Text("L'IA tourne sur le serveur Fonte, avec ton compte : aucune clé n'est rangée sur le téléphone.")
                }
            } else if let status {
                Section {
                    if status.allowed {
                        Toggle("IA activée sur mon compte", isOn: Binding(get: { status.enabled }, set: { value in Task { await setEnabled(value) } }))
                            .disabled(loading)
                    } else if status.requested == true {
                        Label("Accès demandé\(FonteAPI.date(status.requestedAt).map { " le \($0.formatted(date: .abbreviated, time: .omitted))" } ?? ""). Tu seras prévenu quand il sera accordé.",
                              systemImage: "hourglass")
                    } else {
                        Button { Task { await requestAccess() } } label: { Label("Demander l'accès à l'IA", systemImage: "hand.raised") }
                            .disabled(loading)
                    }
                    if let model = status.model, status.allowed { LabeledContent("Modèle", value: model) }
                } header: {
                    Text("Mon compte")
                } footer: {
                    Text(status.allowed ? "Coupée, aucune donnée n'est envoyée à l'IA." : "L'IA est ouverte compte par compte. Ta demande part à l'administrateur.")
                }
                if status.allowed, let usage = status.usage, !usage.isEmpty {
                    Section("Utilisé aujourd'hui") {
                        ForEach(usage.keys.sorted(), id: \.self) { kind in
                            let value = usage[kind]!
                            LabeledContent(Self.label(kind), value: value.limit.map { "\(value.used) / \($0)" } ?? "\(value.used)")
                        }
                    }
                }
            } else if loading {
                ProgressView()
            }
            if let error {
                Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.footnote) }
            }
        }
        .navigationTitle("Intelligence artificielle")
        .task { if sync.isConnected { await load() } }
        .refreshable { await load() }
    }

    private static func label(_ kind: String) -> String {
        switch kind {
        case "chat": "Coach"
        case "nutrition": "Estimations de repas"
        case "meal_plan", "mealPlan", "plan": "Plans de repas"
        case "review": "Bilans de séance"
        case "weekly": "Bilans de la semaine"
        default: kind.capitalized
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do { status = try await FonteAPI.get("ai"); error = nil } catch { self.error = error.localizedDescription }
    }

    private func setEnabled(_ enabled: Bool) async {
        loading = true
        defer { loading = false }
        struct Body: Encodable { let enabled: Bool }
        do { status = try await FonteAPI.send("PUT", "ai", body: Body(enabled: enabled)); error = nil } catch { self.error = error.localizedDescription }
    }

    private func requestAccess() async {
        loading = true
        defer { loading = false }
        do { status = try await FonteAPI.send("POST", "ai/request"); error = nil } catch { self.error = error.localizedDescription }
    }
}
