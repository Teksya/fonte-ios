// Supprimer le compte, comme « Supprimer mon compte » dans Réglages du site : tu retapes ton adresse e-mail,
// tout est effacé sur le site pour de bon, puis le téléphone oublie le compte. Ses données à lui restent.
// Route DELETE /api/ios/account.
import SwiftUI

struct DeleteAccountView: View {
    /// L'adresse du compte (`settings.account.email`), à retaper.
    let email: String
    /// Le compte n'existe plus : l'écran d'avant le dit aussi (il peut se refermer une fois le téléphone déconnecté).
    var onDeleted: () -> Void = {}

    @State private var typed = ""
    @State private var confirming = false
    @State private var deleting = false
    @State private var deleted = false
    @State private var exporting = false
    @State private var shared: SharedFile?
    @State private var error: String?

    private var sync: SyncService { SyncService.shared }

    /// Comme le site : la casse et les espaces autour ne comptent pas.
    private var matches: Bool {
        typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var body: some View {
        Group {
            if deleted {
                AccountDeletedMessage()
            } else {
                form
            }
        }
        .navigationTitle("Supprimer mon compte")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(deleting)
        .sheet(item: $shared) { file in
            ShareSheet(items: [file.url]).presentationDetents([.medium, .large])
        }
        .confirmationDialog("Supprimer ton compte pour de bon ?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Supprimer mon compte", role: .destructive) { Task { await deleteAccount() } }
        } message: {
            Text("C'est immédiat et sans retour.")
        }
    }

    private var form: some View {
        Form {
            Section {
                Text("Tout est effacé tout de suite et pour de bon : séances, programmes, records, mesures, photos, journal, coach, profil public et sa photo. Les autres appareils connectés à ce compte sont déconnectés.")
                Text("Sur ce téléphone, tes données restent : tu peux continuer à te servir de l'app sans compte.")
                    .foregroundStyle(.secondary)
            } header: {
                Text("Ce qui est supprimé")
            }

            Section {
                Button {
                    Task { await exportBackup() }
                } label: {
                    HStack {
                        Label("Exporter ma sauvegarde d'abord", systemImage: "square.and.arrow.down")
                        if exporting { Spacer(); ProgressView() }
                    }
                }
                .disabled(exporting || deleting)
            } footer: {
                Text("Un fichier avec tout ton compte, à garder. Tu pourras le restaurer sur un nouveau compte (Mes données › Importer).")
            }

            Section {
                TextField(email, text: $typed)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(deleting)
                Button(role: .destructive) {
                    confirming = true
                } label: {
                    HStack {
                        Text("Supprimer mon compte")
                        if deleting { Spacer(); ProgressView() }
                    }
                    .frame(maxWidth: .infinity)
                }
                .disabled(!matches || deleting)
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.footnote)
                }
            } header: {
                Text("Retape ton adresse e-mail")
            } footer: {
                Text("Pour confirmer, tape \(email).")
            }
        }
    }

    private func exportBackup() async {
        exporting = true
        defer { exporting = false }
        do {
            shared = SharedFile(url: try await DataExport.download(.backup))
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func deleteAccount() async {
        struct Body: Encodable { let confirm: String }
        struct Done: Decodable { let ok: Bool? }
        deleting = true
        defer { deleting = false }
        do {
            let _: Done = try await FonteAPI.send("DELETE", "account", body: Body(confirm: typed.trimmingCharacters(in: .whitespacesAndNewlines)))
        } catch {
            self.error = error.localizedDescription
            return
        }
        // Le jeton ne marche plus : le téléphone oublie le compte (curseur de synchro compris). Ses données restent.
        deleted = true
        onDeleted()
        await sync.disconnect()
    }
}

/// Après la suppression du compte.
struct AccountDeletedMessage: View {
    var body: some View {
        ContentUnavailableView {
            Label("Compte supprimé", systemImage: "checkmark.circle")
        } description: {
            Text("Ton compte et tout ce qu'il contenait sont effacés du site, et ce téléphone n'est plus connecté. Tes séances, mesures et repas restent dans l'app, sur ce téléphone.")
        }
    }
}
