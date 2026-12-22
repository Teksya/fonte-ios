// Le profil public, comme la page Profil public du site : une page que tout le monde peut ouvrir sans compte
// (https://fonte.nullpoint.fr/u/<pseudo>), avec ce que tu choisis d'y montrer. Routes /api/ios/public-profile.
import SwiftUI
import PhotosUI

/// Ce que renvoie `GET /api/ios/public-profile` (et `PUT`, et l'envoi ou le retrait de la photo).
struct PublicProfile: Decodable {
    struct Avatar: Decodable {
        var url: String?
        var expiresAt: String?
        var download: String?
    }

    /// Une partie que la page peut montrer (stats, streak, muscles, records, recent, since).
    struct Part: Decodable, Identifiable {
        var key: String
        var label: String
        var shown: Bool
        var id: String { key }
    }

    var enabled: Bool
    /// `""` tant que le profil n'a jamais été enregistré.
    var slug: String
    var suggestedSlug: String?
    var name: String?
    var bio: String?
    var avatar: Avatar?
    var sections: [Part]
    var url: String?
}

struct PublicProfileView: View {
    @State private var profile: PublicProfile?
    @State private var enabled = false
    @State private var slug = ""
    @State private var name = ""
    @State private var bio = ""
    @State private var shown: Set<String> = []
    @State private var photo: UIImage?
    @State private var picked: PhotosPickerItem?
    @State private var saving = false
    @State private var sendingPhoto = false
    @State private var error: String?
    @State private var photoError: String?
    @State private var saved = false
    @State private var copied = false

    private var sync: SyncService { SyncService.shared }

    var body: some View {
        Group {
            if !sync.isConnected {
                ConnectAccountPrompt(message: "Le profil public est une page du site Fonte, rangée avec ton compte.")
            } else if let profile {
                form(profile)
            } else if let error {
                ContentUnavailableView {
                    Label("Profil indisponible", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Réessayer") { Task { await load() } }.glassButton()
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Profil public")
        .task { if sync.isConnected && profile == nil { await load() } }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task { await sendPhoto(item) }
        }
    }

    private func form(_ profile: PublicProfile) -> some View {
        Form {
            Section {
                Toggle("Rendre mon profil public", isOn: $enabled)
            } footer: {
                Text("Tant que c'est coupé, la page ne montre rien. Jamais montrés : ton e-mail, ton poids, tes mensurations, tes photos de progression, ta nutrition, tes notes et le coach.")
            }

            Section {
                HStack(spacing: 16) {
                    avatarView
                    VStack(alignment: .leading, spacing: 8) {
                        PhotosPicker(selection: $picked, matching: .images) {
                            Label(profile.avatar == nil ? "Choisir une photo" : "Changer la photo", systemImage: "photo")
                        }
                        .disabled(sendingPhoto)
                        if profile.avatar != nil {
                            Button(role: .destructive) { Task { await deletePhoto() } } label: {
                                Label("Retirer la photo", systemImage: "trash")
                            }
                            .disabled(sendingPhoto)
                        }
                    }
                    .buttonStyle(.borderless)
                }
                if let photoError {
                    Label(photoError, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.footnote)
                }
            } header: {
                Text("Photo")
            } footer: {
                Text("Recadrée en carré au centre, puis réduite à 500 × 500 px. Elle est enregistrée tout de suite.")
            }

            Section {
                LabeledContent("Pseudo") {
                    TextField(profile.suggestedSlug ?? "ton-pseudo", text: $slug)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.asciiCapable)
                        .multilineTextAlignment(.trailing)
                }
                LabeledContent("Nom affiché") {
                    TextField("Ton prénom", text: $name)
                        .multilineTextAlignment(.trailing)
                }
                VStack(alignment: .leading, spacing: 4) {
                    TextField("Bio, par exemple « Trois séances par semaine »", text: $bio, axis: .vertical)
                        .lineLimit(2...5)
                    Text("\(bio.count) / 160").font(.caption2).foregroundStyle(bio.count > 160 ? Color.red : Color.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            } header: {
                Text("Qui tu es")
            } footer: {
                Text("Pseudo : 3 à 30 caractères, lettres minuscules, chiffres et tirets. Nom : 40 caractères au plus.")
            }

            Section("Ce que la page montre") {
                ForEach(profile.sections) { part in
                    Toggle(part.label, isOn: Binding(
                        get: { shown.contains(part.key) },
                        set: { on in if on { shown.insert(part.key) } else { shown.remove(part.key) } }
                    ))
                }
            }

            if let link = profile.url.flatMap { URL(string: $0) } {
                Section {
                    Text(link.absoluteString).font(.footnote).textSelection(.enabled)
                    Button {
                        UIPasteboard.general.url = link
                        copied = true
                    } label: {
                        Label(copied ? "Lien copié" : "Copier le lien", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    ShareLink(item: link) { Label("Partager le lien", systemImage: "square.and.arrow.up") }
                    if profile.enabled {
                        Link(destination: link) { Label("Voir ma page", systemImage: "safari") }
                    }
                } header: {
                    Text("Ton lien")
                } footer: {
                    Text(profile.enabled ? "Tout le monde peut ouvrir cette page, sans compte." : "Le lien ne montre rien tant que ton profil n'est pas public.")
                }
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
        }
        .refreshable { await load() }
        .onChange(of: enabled) { _, _ in saved = false }
        .onChange(of: slug) { _, _ in saved = false }
        .onChange(of: name) { _, _ in saved = false }
        .onChange(of: bio) { _, _ in saved = false }
        .onChange(of: shown) { _, _ in saved = false }
    }

    private var avatarView: some View {
        ZStack {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill()
            } else {
                Image(systemName: "person.crop.circle.fill").resizable().scaledToFit().foregroundStyle(.secondary)
            }
            if sendingPhoto {
                Circle().fill(.black.opacity(0.35))
                ProgressView().tint(.white)
            }
        }
        .frame(width: 72, height: 72)
        .clipShape(Circle())
        .accessibilityLabel("Photo de profil")
    }

    // MARK: - Site

    /// Reprend les valeurs du site dans le formulaire.
    private func apply(_ profile: PublicProfile) {
        self.profile = profile
        enabled = profile.enabled
        slug = profile.slug.isEmpty ? (profile.suggestedSlug ?? "") : profile.slug
        name = profile.name ?? ""
        bio = profile.bio ?? ""
        shown = Set(profile.sections.filter(\.shown).map(\.key))
        copied = false
    }

    private func load() async {
        do {
            let profile: PublicProfile = try await FonteAPI.get("public-profile")
            apply(profile)
            error = nil
            saved = false
            await loadPhoto(profile)
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// La photo par la route avec le jeton : elle marche même quand le profil n'est pas public (l'adresse signée, non).
    private func loadPhoto(_ profile: PublicProfile) async {
        guard profile.avatar != nil else { photo = nil; return }
        do {
            let file = try await FonteAPI.download("public-profile/avatar")
            photo = UIImage(data: file.data)
        } catch {
            photo = nil
        }
    }

    private func save() async {
        struct Body: Encodable {
            let enabled: Bool
            let slug: String
            let name: String
            let bio: String
            let sections: [String]
        }
        saving = true
        defer { saving = false }
        let order = profile?.sections.map(\.key) ?? []
        let body = Body(
            enabled: enabled,
            slug: slug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            bio: bio.trimmingCharacters(in: .whitespacesAndNewlines),
            sections: order.filter { shown.contains($0) }
        )
        do {
            let updated: PublicProfile = try await FonteAPI.send("PUT", "public-profile", body: body)
            apply(updated)
            error = nil
            saved = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func sendPhoto(_ item: PhotosPickerItem) async {
        struct Body: Encodable { let image: String }
        sendingPhoto = true
        defer { sendingPhoto = false; picked = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data),
                  let jpeg = Self.squareJPEG(image) else {
                photoError = "Cette image ne se lit pas. Choisis une autre photo."
                return
            }
            let updated: PublicProfile = try await FonteAPI.send("POST", "public-profile/avatar", body: Body(image: jpeg.base64EncodedString()))
            // Le site peut avoir enregistré le pseudo proposé avec la photo : on garde ce que tu as tapé ailleurs.
            profile = updated
            if slug.isEmpty { slug = updated.slug.isEmpty ? (updated.suggestedSlug ?? "") : updated.slug }
            photo = UIImage(data: jpeg)
            photoError = nil
        } catch {
            photoError = error.localizedDescription
        }
    }

    private func deletePhoto() async {
        sendingPhoto = true
        defer { sendingPhoto = false }
        do {
            let updated: PublicProfile = try await FonteAPI.send("DELETE", "public-profile/avatar")
            profile = updated
            photo = nil
            photoError = nil
        } catch {
            photoError = error.localizedDescription
        }
    }

    /// Recadre au centre en carré et réduit à 500 × 500 px au plus (comme le navigateur sur le site), en JPEG.
    static func squareJPEG(_ image: UIImage, side: CGFloat = 500) -> Data? {
        // `size` tient compte de l'orientation de la photo, et `draw(in:)` aussi.
        let size = image.size
        let edge = min(size.width, size.height)
        guard edge > 0 else { return nil }
        let target = min(side, edge.rounded(.down))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let square = CGRect(x: 0, y: 0, width: target, height: target)
        let result = UIGraphicsImageRenderer(size: square.size, format: format).image { context in
            // Fond blanc sous une image transparente (le JPEG n'a pas de transparence).
            UIColor.white.setFill()
            context.fill(square)
            let factor = target / edge
            let drawn = CGSize(width: size.width * factor, height: size.height * factor)
            image.draw(in: CGRect(x: (target - drawn.width) / 2, y: (target - drawn.height) / 2, width: drawn.width, height: drawn.height))
        }
        return result.jpegData(compressionQuality: 0.85)
    }
}
