// Mes données, comme la page du site : exporter la sauvegarde (JSON) ou l'historique (CSV), importer un historique
// (Fonte, Strong, Hevy) ou restaurer une sauvegarde. Routes /api/ios/data. Après un import, une synchro ramène
// sur le téléphone ce que le site a changé.
import SwiftUI
import GRDB
import FonteKit
import UniformTypeIdentifiers

/// Les fichiers d'export du site, rangés dans le dossier temporaire pour la feuille de partage.
enum DataExport {
    enum Kind: String {
        case backup, csv
    }

    static func download(_ kind: Kind) async throws -> URL {
        let file = try await FonteAPI.download("data/export", query: [URLQueryItem(name: "format", value: kind.rawValue)], timeout: 300)
        let day = Date.now.formatted(.iso8601.year().month().day())
        let fallback = kind == .csv ? "muscu-historique-\(day).csv" : "muscu-sauvegarde-\(day).json"
        return try write(file.data, named: file.filename ?? fallback)
    }

    /// L'historique du téléphone, sans compte ni réseau : les colonnes du CSV du site (src/history.ts), qui sait donc le relire.
    static func localCSV() async throws -> URL {
        let text = try await AppDatabase.shared.writer.read { db in try csv(db) }
        let day = Date.now.formatted(.iso8601.year().month().day())
        return try write(Data(text.utf8), named: "muscu-historique-\(day).csv")
    }

    private static func csv(_ db: Database) throws -> String {
        var lines = ["Date,Séance,Durée (min),Exercice,Série,Poids (kg),Reps,Effort (RPE),Échauffement,Notes"]
        for workout in try Queries.finishedWorkouts(db).reversed() {
            let detail = try Queries.detail(of: workout, db, withHints: false)
            let minutes = Int((workout.duration / 60).rounded())
            for entry in detail.entries {
                for (index, set) in entry.doneSets.enumerated() {
                    let cells: [String] = [workout.startedAt.ISO8601Format(), workout.name, String(minutes), entry.exercise.name, String(index + 1),
                                 plain(set.weight), set.reps.map(String.init) ?? "", plain(set.rpe),
                                 set.type == .warmup ? "oui" : "", workout.notes ?? ""]
                    lines.append(cells.map(cell).joined(separator: ","))
                }
            }
        }
        // Marque UTF-8 au début : Excel lit alors les accents.
        return "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
    }

    /// Un nombre avec un point, sans séparateur de milliers, quelle que soit la langue du téléphone.
    private static func plain(_ value: Double?) -> String {
        guard let value else { return "" }
        return value == value.rounded() ? String(Int(value)) : String(value)
    }

    /// Entre guillemets si besoin. On cherche par scalaires : pour Swift, « \r\n » est un seul caractère.
    private static func cell(_ text: String) -> String {
        let special = ",;\"\n\r".unicodeScalars
        guard text.unicodeScalars.contains(where: { special.contains($0) }) else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func write(_ data: Data, named name: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Export", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        try data.write(to: url, options: .atomic)
        return url
    }
}

/// Un fichier à partager (feuille présentée avec `.sheet(item:)`).
struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

/// La feuille de partage d'iOS : Enregistrer dans Fichiers, AirDrop, Mail…
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Ce que renvoie `POST /api/ios/data/import` : le message de la page.
struct DataImportResult: Decodable {
    var kind: String?
    var title: String
    var body: String?
}

enum DataImportFormat: String, CaseIterable, Identifiable {
    case auto, muscu, strong, hevy, backup

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: String(localized: "Reconnaître tout seul (CSV)")
        case .muscu: String(localized: "Historique Fonte (CSV)")
        case .strong: String(localized: "Strong (CSV)")
        case .hevy: String(localized: "Hevy (CSV)")
        case .backup: String(localized: "Sauvegarde Fonte (JSON)")
        }
    }

    var help: String {
        switch self {
        case .auto: "Un CSV de Fonte, Strong ou Hevy, reconnu d'après ses colonnes. Ajoute les séances à ton historique."
        case .muscu: "Le fichier « Historique (CSV) » de Fonte. Ajoute les séances à ton historique."
        case .strong: "Dans Strong : Profil › Réglages › Exporter les données. Ajoute les séances à ton historique."
        case .hevy: "Dans Hevy : Profil › Réglages › Exporter et importer › Exporter les séances. Ajoute les séances à ton historique."
        case .backup: "Une sauvegarde Fonte (.json). Elle remplace toutes les données de ton compte."
        }
    }

    /// Les CSV d'autres apps peuvent être en livres ; celui de Fonte est en kg.
    var mayUsePounds: Bool { self == .auto || self == .strong || self == .hevy }

    /// Taille du fichier acceptée par le site.
    var maxBytes: Int { self == .backup ? 50 * 1024 * 1024 : 10 * 1024 * 1024 }
}

struct DataView: View {
    @State private var exporting: DataExport.Kind?
    @State private var shared: SharedFile?
    @State private var exportError: String?

    @State private var format: DataImportFormat = .auto
    @State private var pounds = false
    @State private var picking = false
    @State private var importing: String?
    @State private var pendingBackup: PendingImport?
    @State private var result: DataImportResult?
    @State private var importError: String?

    private var sync: SyncService { SyncService.shared }

    /// Un fichier lu, prêt à partir.
    struct PendingImport {
        let name: String
        let data: Data
        let format: DataImportFormat
        let pounds: Bool
    }

    var body: some View {
        Group {
            if sync.isConnected {
                connected
            } else {
                LocalDataForm()
            }
        }
        .navigationTitle("Mes données")
    }

    private var connected: some View {
        form
        .sheet(item: $shared) { file in
            ShareSheet(items: [file.url]).presentationDetents([.medium, .large])
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.commaSeparatedText, .json, .plainText]) { picked in
            read(picked)
        }
        .confirmationDialog("Remplacer mes données ?", isPresented: Binding(get: { pendingBackup != nil }, set: { if !$0 { pendingBackup = nil } }),
                            titleVisibility: .visible, presenting: pendingBackup) { pending in
            Button("Remplacer mes données", role: .destructive) { Task { await send(pending) } }
            Button("Annuler", role: .cancel) { pendingBackup = nil }
        } message: { pending in
            Text("Toutes les données de ton compte (séances, programmes, exercices, mesures, journal, réglages) seront remplacées par celles de « \(pending.name) ». Le site garde une copie de ce qui est remplacé.")
        }
    }

    private var form: some View {
        Form {
            Section {
                exportButton(.backup, title: "Sauvegarde complète (JSON)", symbol: "archivebox")
                exportButton(.csv, title: "Historique des séances (CSV)", symbol: "tablecells")
                if let exportError {
                    Label(exportError, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.footnote)
                }
            } header: {
                Text("Exporter")
            } footer: {
                Text("La sauvegarde contient tout ton compte : exercices, séances types, historique, mesures, journal, aliments perso, recettes, coach, réglages. L'historique a une ligne par série, il s'ouvre dans Numbers ou Excel.")
            }

            Section {
                Picker("Format", selection: $format) {
                    ForEach(DataImportFormat.allCases) { Text($0.label).tag($0) }
                }
                if format.mayUsePounds {
                    Toggle("Charges en livres (lb)", isOn: $pounds)
                }
                Button {
                    importError = nil
                    picking = true
                } label: {
                    HStack {
                        Label("Choisir un fichier", systemImage: "doc.badge.plus")
                        if importing != nil { Spacer(); ProgressView() }
                    }
                }
                .disabled(importing != nil)
                if let importing {
                    Text("Envoi de « \(importing) »…").font(.footnote).foregroundStyle(.secondary)
                }
                if let importError {
                    Label(importError, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.footnote)
                }
            } header: {
                Text("Importer")
            } footer: {
                Text(format.help + (format == .backup ? "" : " Une séance déjà présente (même date et heure de début) est ignorée : importer deux fois le même fichier ne crée pas de doublon."))
            }

            if let result {
                Section("Résultat") {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(result.title, systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(.green)
                        if let body = result.body, !body.isEmpty { Text(body).font(.subheadline) }
                        if sync.isSyncing {
                            Text("Synchro avec le téléphone…").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func exportButton(_ kind: DataExport.Kind, title: String, symbol: String) -> some View {
        Button {
            Task { await export(kind) }
        } label: {
            HStack {
                Label(title, systemImage: symbol)
                if exporting == kind { Spacer(); ProgressView() }
            }
        }
        .disabled(exporting != nil)
    }

    private func export(_ kind: DataExport.Kind) async {
        exporting = kind
        defer { exporting = nil }
        do {
            shared = SharedFile(url: try await DataExport.download(kind))
            exportError = nil
        } catch {
            exportError = error.localizedDescription
        }
    }

    // MARK: - Import

    /// Lit le fichier choisi (hors du bac à sable : accès accordé le temps de la lecture).
    private func read(_ picked: Result<URL, Error>) {
        switch picked {
        case .failure(let error):
            importError = error.localizedDescription
        case .success(let url):
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            // Un .json avec « Reconnaître tout seul » : c'est une sauvegarde (l'automatique ne lit que les CSV).
            let chosen: DataImportFormat = format == .auto && url.pathExtension.lowercased() == "json" ? .backup : format
            do {
                let data = try Data(contentsOf: url)
                guard !data.isEmpty else { importError = "Fichier vide ou illisible."; return }
                guard data.count <= chosen.maxBytes else {
                    importError = "Fichier trop gros : \(chosen.maxBytes / 1024 / 1024) Mo au plus."
                    return
                }
                let pending = PendingImport(name: url.lastPathComponent, data: data, format: chosen, pounds: chosen.mayUsePounds && pounds)
                if chosen == .backup {
                    // Elle remplace tout : on demande d'abord, comme la page (« Remplacer mes données »).
                    pendingBackup = pending
                } else {
                    Task { await send(pending) }
                }
            } catch {
                importError = "Le fichier ne se lit pas : \(error.localizedDescription)"
            }
        }
    }

    private func send(_ pending: PendingImport) async {
        struct Body: Encodable {
            let format: String
            let content: String
            let encoding: String
            let pounds: Bool
        }
        pendingBackup = nil
        importing = pending.name
        result = nil
        importError = nil
        defer { importing = nil }
        do {
            // En base64 : le site le lit en UTF-8, quel que soit l'encodage annoncé par le fichier.
            let content = await Self.base64(pending.data)
            let body = Body(format: pending.format.rawValue, content: content, encoding: "base64", pounds: pending.pounds)
            let response: DataImportResult = try await FonteAPI.send("POST", "data/import", body: body, timeout: 300)
            result = response
        } catch {
            importError = error.localizedDescription
            return
        }
        // Le site a changé des séances (ou tout remplacé) : la synchro les ramène sur le téléphone.
        // Une synchro déjà en cours n'en lance pas d'autre : on attend qu'elle finisse.
        var waited = 0
        while sync.isSyncing && waited < 100 {
            try? await Task.sleep(for: .milliseconds(300))
            waited += 1
        }
        await sync.syncIfConnected()
    }

    /// Hors du fil principal : une sauvegarde peut peser des dizaines de Mo.
    private nonisolated static func base64(_ data: Data) async -> String {
        data.base64EncodedString()
    }
}
