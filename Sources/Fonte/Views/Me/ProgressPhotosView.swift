import SwiftUI
import PhotosUI

// Photos de progression : privées, gardées seulement sur le téléphone (jamais envoyées au site), rangées par date,
// avec une comparaison avant / après.

struct ProgressPhoto: Identifiable, Hashable {
    let url: URL
    let date: Date
    var id: URL { url }
}

enum ProgressPhotoStore {
    static var folder: URL {
        let url = URL.applicationSupportDirectory.appending(path: "PhotosProgression", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static let format: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
        return formatter
    }()

    /// Les photos, la plus récente d'abord. La date est dans le nom du fichier.
    static func all() -> [ProgressPhoto] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "jpg" }.compactMap { url in
            let stamp = String(url.deletingPathExtension().lastPathComponent.prefix(19))
            return format.date(from: stamp).map { ProgressPhoto(url: url, date: $0) }
        }
        .sorted { $0.date > $1.date }
    }

    static func save(_ image: UIImage, date: Date) throws {
        // Réduite à 1600 px de large : assez pour comparer, sans remplir le téléphone.
        let scale = min(1, 1600 / max(image.size.width, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let resized = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let data = resized.jpegData(compressionQuality: 0.85) else { return }
        let name = "\(format.string(from: date))_\(UUID().uuidString.prefix(8)).jpg"
        try data.write(to: folder.appending(path: name), options: [.atomic, .completeFileProtection])
    }

    static func delete(_ photo: ProgressPhoto) {
        try? FileManager.default.removeItem(at: photo.url)
    }
}

struct ProgressPhotosView: View {
    @State private var photos = ProgressPhotoStore.all()
    @State private var picked: [PhotosPickerItem] = []
    @State private var comparing = false
    @State private var shown: ProgressPhoto?
    @State private var error: String?

    var body: some View {
        let months = Dictionary(grouping: photos) {
            Calendar.current.dateInterval(of: .month, for: $0.date)?.start ?? $0.date
        }
        List {
            Section {
                PhotosPicker(selection: $picked, maxSelectionCount: 10, matching: .images) {
                    Label("Ajouter des photos", systemImage: "plus")
                }
                if photos.count >= 2 {
                    Button { comparing = true } label: { Label("Comparer avant / après", systemImage: "rectangle.split.2x1") }
                }
                if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            } footer: {
                Text("Tes photos restent sur ce téléphone : elles ne partent jamais sur le site. Prends-les au même endroit, avec la même lumière, pour bien comparer.")
            }
            ForEach(months.keys.sorted(by: >), id: \.self) { month in
                Section(month.formatted(.dateTime.month(.wide).year())) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 6)], spacing: 6) {
                        ForEach(months[month] ?? []) { photo in
                            Button { shown = photo } label: { PhotoThumb(photo: photo) }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Photo du \(photo.date.formatted(date: .long, time: .omitted))")
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6))
                }
            }
        }
        .navigationTitle("Photos de progression")
        .overlay {
            if photos.isEmpty {
                ContentUnavailableView("Pas encore de photo", systemImage: "camera",
                                       description: Text("Une photo par mois suffit pour voir ce que la balance ne montre pas."))
            }
        }
        .onChange(of: picked) { _, items in Task { await importPhotos(items) } }
        .sheet(item: $shown) { photo in
            PhotoDetail(photo: photo) {
                ProgressPhotoStore.delete(photo)
                photos = ProgressPhotoStore.all()
            }
        }
        .sheet(isPresented: $comparing) { PhotoCompareView(photos: photos) }
    }

    private func importPhotos(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }
        for item in items {
            do {
                guard let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { continue }
                // La date de la photo si elle est connue, sinon maintenant.
                try ProgressPhotoStore.save(image, date: Self.captureDate(data) ?? .now)
            } catch {
                self.error = "Photo non ajoutée : \(error.localizedDescription)"
            }
        }
        picked = []
        photos = ProgressPhotoStore.all()
    }

    /// La date de prise de vue (EXIF), si la photo l'a.
    static func captureDate(_ data: Data) -> Date? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: text)
    }
}

private struct PhotoThumb: View {
    let photo: ProgressPhoto
    var body: some View {
        Color(.tertiarySystemFill)
            .aspectRatio(3 / 4, contentMode: .fit)
            .overlay {
                if let image = UIImage(contentsOfFile: photo.url.path) {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .bottomLeading) {
                Text(photo.date.formatted(.dateTime.day().month(.abbreviated)))
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(5)
            }
    }
}

private struct PhotoDetail: View {
    @Environment(\.dismiss) private var dismiss
    let photo: ProgressPhoto
    var delete: () -> Void
    @State private var confirming = false

    var body: some View {
        NavigationStack {
            Group {
                if let image = UIImage(contentsOfFile: photo.url.path) {
                    Image(uiImage: image).resizable().scaledToFit()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(photo.date.formatted(date: .long, time: .omitted))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                ToolbarItem(placement: .destructiveAction) {
                    Button(role: .destructive) { confirming = true } label: { Label("Supprimer", systemImage: "trash") }
                }
            }
            .confirmationDialog("Supprimer cette photo ?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) { delete(); dismiss() }
            }
        }
    }
}

/// Avant / après : deux photos superposées, un curseur pour passer de l'une à l'autre.
private struct PhotoCompareView: View {
    @Environment(\.dismiss) private var dismiss
    let photos: [ProgressPhoto]
    @State private var before: ProgressPhoto?
    @State private var after: ProgressPhoto?
    @State private var split = 0.5

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack {
                    picker("Avant", $before)
                    picker("Après", $after)
                }
                if let before, let after,
                   let a = UIImage(contentsOfFile: before.url.path), let b = UIImage(contentsOfFile: after.url.path) {
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Image(uiImage: b).resizable().scaledToFit()
                                .frame(width: geometry.size.width, height: geometry.size.height)
                            Image(uiImage: a).resizable().scaledToFit()
                                .frame(width: geometry.size.width, height: geometry.size.height)
                                .mask(alignment: .leading) { Rectangle().frame(width: geometry.size.width * split) }
                            Rectangle().fill(.white).frame(width: 2).offset(x: geometry.size.width * split - 1)
                                .shadow(radius: 2)
                        }
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                            split = min(1, max(0, value.location.x / max(geometry.size.width, 1)))
                        })
                    }
                    let days = Calendar.current.dateComponents([.day], from: before.date, to: after.date).day ?? 0
                    Text("\(abs(days)) jours d'écart. Fais glisser pour passer de l'une à l'autre.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding()
            .navigationTitle("Avant / après")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .onAppear {
                before = before ?? photos.last
                after = after ?? photos.first
            }
        }
    }

    private func picker(_ title: String, _ selection: Binding<ProgressPhoto?>) -> some View {
        Picker(title, selection: selection) {
            ForEach(photos) { photo in
                Text(photo.date.formatted(date: .abbreviated, time: .omitted)).tag(Optional(photo))
            }
        }
        .pickerStyle(.menu)
        .frame(maxWidth: .infinity)
    }
}
