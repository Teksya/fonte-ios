import SwiftUI
import FonteKit
import UniformTypeIdentifiers

/// « Mes données » sans compte : sauvegarder tout le téléphone dans un fichier, le restaurer, exporter l'historique.
struct LocalDataForm: View {
    @State private var working: Step?
    @State private var shared: SharedFile?
    @State private var error: String?
    @State private var picking = false
    @State private var pending: Pending?
    @State private var restored: LocalBackup.Summary?

    enum Step { case backup, csv, restore }

    /// Une sauvegarde ouverte et vérifiée, pas encore restaurée.
    struct Pending {
        let file: URL
        let summary: LocalBackup.Summary
    }

    var body: some View {
        Form {
            Section {
                Button { run(.backup) { shared = SharedFile(url: try await Self.background { try LocalBackup.create() }) } } label: {
                    row("Sauvegarde complète", symbol: "archivebox", task: .backup)
                }
                Button { picking = true } label: { row("Restaurer une sauvegarde", symbol: "arrow.counterclockwise", task: .restore) }
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.footnote)
                }
                if let restored {
                    Label("Sauvegarde restaurée : \(restored.workouts) séances, \(restored.routines) séances types.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green).font(.footnote)
                }
            } header: {
                Text("Sauvegarde")
            } footer: {
                Text("Un fichier avec tes séances, séances types, exercices, mesures, objectifs, journal, aliments, recettes et réglages. Garde-le dans iCloud Drive ou envoie-le sur ton prochain iPhone. Les photos de progression n'y sont pas.")
            }
            .disabled(working != nil)
            Section {
                Button { run(.csv) { shared = SharedFile(url: try await DataExport.localCSV()) } } label: {
                    row("Historique des séances (CSV)", symbol: "tablecells", task: .csv)
                }
            } header: {
                Text("Exporter")
            } footer: {
                Text("Une ligne par série faite, à ouvrir dans Numbers ou Excel.")
            }
            .disabled(working != nil)
            Section {
                ConnectAccountPrompt(message: String(localized: "Avec un compte Fonte, la sauvegarde est automatique, et tu peux importer un historique Strong ou Hevy."))
            }
        }
        .sheet(item: $shared) { file in
            ShareSheet(items: [file.url]).presentationDetents([.medium, .large])
        }
        // `.data` : iOS ne connaît pas toujours l'extension .sqlite. Le contenu est vérifié à l'ouverture.
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { picked in
            run(.restore) {
                let url = try picked.get()
                let opened = try await Self.background { try LocalBackup.open(url) }
                pending = Pending(file: opened.file, summary: opened.summary)
            }
        }
        .confirmationDialog("Remplacer les données du téléphone ?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible, presenting: pending) { backup in
            Button("Remplacer mes données", role: .destructive) { restore(backup) }
            Button("Annuler", role: .cancel) { try? FileManager.default.removeItem(at: backup.file) }
        } message: { backup in
            Text(Self.message(backup.summary))
        }
    }

    private static func message(_ summary: LocalBackup.Summary) -> String {
        let last = summary.lastWorkout.map { $0.formatted(date: .long, time: .omitted) } ?? "—"
        return String(localized: "Cette sauvegarde contient \(summary.workouts) séances (la dernière : \(last)), \(summary.routines) séances types et \(summary.foodEntries) lignes de journal. Elle remplace tout ce qui est sur ce téléphone, sans retour possible. Fais d'abord une sauvegarde si tu veux garder tes données actuelles.")
    }

    private func row(_ title: LocalizedStringKey, symbol: String, task: Step) -> some View {
        HStack {
            Label(title, systemImage: symbol)
            if working == task { Spacer(); ProgressView() }
        }
    }

    private func restore(_ backup: Pending) {
        run(.restore) {
            defer { try? FileManager.default.removeItem(at: backup.file) }
            RestTimer.shared.endAll()
            try await Self.background { try LocalBackup.restore(backup.file) }
            restored = backup.summary
            await ReminderService.refresh()
            await WidgetService.refresh()
        }
    }

    private func run(_ task: Step, _ action: @escaping @MainActor () async throws -> Void) {
        guard working == nil else { return }
        working = task
        error = nil
        restored = nil
        Task { @MainActor in
            do { try await action() } catch { self.error = error.localizedDescription }
            working = nil
        }
    }

    /// Hors du fil principal : la base peut peser plusieurs Mo.
    private nonisolated static func background<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) async throws -> Value {
        try work()
    }
}
