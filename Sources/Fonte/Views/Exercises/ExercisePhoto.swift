import SwiftUI
import UIKit

// Les photos des exercices. Celles du catalogue sont livrées avec l'app (Resources/ExercisePhotos, deux par exercice :
// le départ et l'arrivée du mouvement), donc visibles sans réseau. Les autres (identifiant choisi à la main) viennent de
// free-exercise-db et sont gardées sur le téléphone après le premier affichage.

enum ExercisePhotoStore {
    private static let memory = NSCache<NSString, UIImage>()

    /// La photo, réduite à `side` pixels de côté au plus. Nil : pas de photo, ou pas de réseau pour une photo jamais vue.
    static func image(key: String, frame: Int, side: CGFloat) async -> UIImage? {
        let id = "\(key)-\(frame)-\(Int(side))" as NSString
        if let known = memory.object(forKey: id) { return known }
        guard let bytes = await load(key: key, frame: frame), let image = UIImage(data: bytes) else { return nil }
        let scale = side / max(image.size.width, image.size.height, 1)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let ready = scale < 1 ? await image.byPreparingThumbnail(ofSize: size) : await image.byPreparingForDisplay()
        let result = ready ?? image
        memory.setObject(result, forKey: id)
        return result
    }

    private static func load(key: String, frame: Int) async -> Data? {
        if let folder = Bundle.main.url(forResource: "ExercisePhotos", withExtension: nil),
           let data = try? Data(contentsOf: folder.appending(path: "\(key)-\(frame).jpg")) {
            return data
        }
        guard let url = Exercise.imageURL(key: key, frame: frame),
              let name = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        let folder = URL.cachesDirectory.appending(path: "ExercisePhotos", directoryHint: .isDirectory)
        let file = folder.appending(path: "\(name)-\(frame).jpg")
        if let data = try? Data(contentsOf: file) { return data }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        return data
    }
}

/// La vignette d'un exercice dans une liste ; sans photo, le symbole de son matériel.
struct ExerciseThumbnail: View {
    let exercise: Exercise
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: exercise.equipment.symbol).foregroundStyle(.secondary)
            }
        }
        .frame(width: 48, height: 48)
        .background(.quaternary)
        .clipShape(.rect(cornerRadius: 8))
        .accessibilityHidden(true)
        .task(id: exercise.photoKey) {
            image = nil
            if let key = exercise.photoKey { image = await ExercisePhotoStore.image(key: key, frame: 0, side: 144) }
        }
    }
}

/// Le mouvement : les deux photos en alternance. Avec « Réduire les animations », elles sont côte à côte.
struct ExerciseMovement: View {
    let key: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frames: [UIImage] = []
    @State private var isLoading = true

    private static let pace = 1.2

    var body: some View {
        Group {
            if frames.count == 2, reduceMotion {
                HStack(spacing: 6) { photo(frames[0]); photo(frames[1]) }
            } else if frames.count == 2 {
                TimelineView(.periodic(from: .now, by: Self.pace)) { context in
                    let atEnd = Int(context.date.timeIntervalSinceReferenceDate / Self.pace) % 2 == 1
                    ZStack {
                        photo(frames[0])
                        photo(frames[1]).opacity(atEnd ? 1 : 0)
                    }
                    .animation(.easeInOut(duration: 0.3), value: atEnd)
                }
            } else if let only = frames.first {
                photo(only)
            } else if isLoading {
                ProgressView()
            } else {
                Text("Photo pas disponible sans réseau.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 160)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Photos du mouvement")
        .task(id: key) {
            isLoading = true
            frames = []
            var loaded: [UIImage] = []
            for frame in 0...1 {
                if let image = await ExercisePhotoStore.image(key: key, frame: frame, side: 1000) { loaded.append(image) }
            }
            guard !Task.isCancelled else { return }
            frames = loaded
            isLoading = false
        }
    }

    private func photo(_ image: UIImage) -> some View {
        Image(uiImage: image).resizable().scaledToFit().clipShape(.rect(cornerRadius: 10))
    }
}
