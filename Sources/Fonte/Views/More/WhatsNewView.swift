// Les nouveautés de chaque version (Resources/changelog.json, écrit pour les utilisateurs) : montrées une fois
// au premier lancement après une mise à jour, et toujours dans Plus > À propos > Nouveautés.
import SwiftUI

struct ChangelogEntry: Decodable, Identifiable, Hashable {
    let version: String
    let date: String
    let items: [String]
    /// Les mêmes nouveautés en anglais.
    let en: [String]?
    var id: String { version }
    /// Dans la langue de l'app.
    var localizedItems: [String] { Bundle.main.preferredLocalizations.first == "en" ? en ?? items : items }
}

enum Changelog {
    static let all: [ChangelogEntry] = {
        guard let url = Bundle.main.url(forResource: "changelog", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([ChangelogEntry].self, from: data)) ?? []
    }()

    static var currentVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }
    private static let seenKey = "whatsNewSeen"

    /// Les nouveautés à montrer maintenant : la version vient de changer et elle en a. Rien à la toute première
    /// installation (l'accueil s'en charge) ; une installation d'avant ce réglage, déjà passée par l'accueil, les voit.
    static func pending(onboarded: Bool) -> ChangelogEntry? {
        let seen = UserDefaults.standard.string(forKey: seenKey)
        guard seen != currentVersion else { return nil }
        guard seen != nil || onboarded else { markSeen(); return nil }
        return all.first { $0.version == currentVersion }
    }

    static func markSeen() { UserDefaults.standard.set(currentVersion, forKey: seenKey) }

    /// « 16 décembre 2026 ».
    static func label(_ day: String) -> String {
        Day.date(day)?.formatted(.dateTime.day().month(.wide).year()) ?? day
    }
}

/// « Quoi de neuf » après une mise à jour.
struct WhatsNewSheet: View {
    @Environment(\.dismiss) private var dismiss
    let entry: ChangelogEntry

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(entry.localizedItems, id: \.self) { item in
                        Label { Text(item) } icon: { Image(systemName: "sparkle").foregroundStyle(.fonte) }
                    }
                } header: {
                    Text("Version \(entry.version) · \(Changelog.label(entry.date))")
                }
            }
            .navigationTitle("Quoi de neuf")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Continuer") { dismiss() }.bold() }
            }
        }
    }
}

/// Toutes les versions, la plus récente d'abord.
struct ChangelogView: View {
    var body: some View {
        List {
            ForEach(Changelog.all) { entry in
                Section("\(entry.version) · \(Changelog.label(entry.date))") {
                    ForEach(entry.localizedItems, id: \.self) { Text($0) }
                }
            }
        }
        .navigationTitle("Nouveautés")
    }
}
