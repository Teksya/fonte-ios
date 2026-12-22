import SwiftUI
import PhotosUI
import FonteKit

/// « Estimer un repas » du site : tu décris ce que tu as mangé, ou tu le prends en photo, l'IA choisit les aliments
/// de la table et leur poids, le calcul fait les chiffres. Tu corriges les grammes, puis tout part au journal.
struct EstimateMealView: View {
    @Environment(\.dismiss) private var dismiss
    @State var meal: Meal
    let day: String

    @State private var text = ""
    @State private var photo: UIImage?
    @State private var picked: PhotosPickerItem?
    @State private var showCamera = false
    @State private var items: [MealEstimate.Item] = []
    @State private var note: String?
    @State private var estimated = false
    @State private var working = false
    @State private var error: String?

    private var canEstimate: Bool {
        !working && (photo != nil || text.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let photo {
                        Image(uiImage: photo).resizable().scaledToFill()
                            .frame(maxWidth: .infinity).frame(height: 200).clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(alignment: .topTrailing) {
                                Button { self.photo = nil } label: {
                                    Image(systemName: "xmark.circle.fill").font(.title2).symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.5))
                                }
                                .accessibilityLabel("Retirer la photo")
                                .padding(8)
                            }
                            .listRowInsets(EdgeInsets())
                    } else {
                        HStack {
                            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                                Button { showCamera = true } label: { Label("Prendre en photo", systemImage: "camera") }
                                    .buttonStyle(.borderless)
                                Spacer()
                            }
                            PhotosPicker(selection: $picked, matching: .images) { Label("Photothèque", systemImage: "photo") }
                                .buttonStyle(.borderless)
                        }
                    }
                    TextField(photo == nil ? "Ex. une assiette de pâtes bolognaise, un yaourt et une pomme" : "Précision facultative : sans la sauce, 200 g de riz…",
                              text: $text, axis: .vertical)
                        .lineLimit(2...8)
                    Picker("Repas", selection: $meal) { ForEach(Meal.allCases) { Text($0.label).tag($0) } }
                    Button {
                        Task { await run() }
                    } label: {
                        HStack {
                            Label("Estimer", systemImage: "wand.and.stars")
                            Spacer()
                            if working { ProgressView() }
                        }
                    }
                    .disabled(!canEstimate)
                } footer: {
                    Text(photo == nil
                         ? "Décris ton repas avec les quantités si tu les connais, ou prends-le en photo. Les valeurs viennent de la table Ciqual."
                         : "Photo prise d'au-dessus, toute l'assiette visible, avec les couverts à côté : l'IA s'en sert pour juger les portions. Vérifie les grammes ensuite.")
                }
                if let error {
                    Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.footnote) }
                }
                if estimated && !items.isEmpty {
                    Section {
                        ForEach($items) { $item in ItemRow(item: $item) }
                            .onDelete { items.remove(atOffsets: $0) }
                    } header: {
                        Text("Ce que l'IA a trouvé")
                    } footer: {
                        VStack(alignment: .leading, spacing: 4) {
                            if let note, !note.isEmpty { Text(note) }
                            Text("Corrige les grammes si besoin : les valeurs suivent. Glisse une ligne pour la retirer.")
                        }
                    }
                    let total = items.reduce(Macros()) { $0 + Macros(kcal: $1.kcal, protein: $1.protein, carbs: $1.carbs, fat: $1.fat) }
                    Section("Total") {
                        LabeledContent("Calories", value: "\(Int(total.kcal)) kcal")
                        LabeledContent("Protéines", value: "\(Format.number(total.protein)) g")
                        LabeledContent("Glucides", value: "\(Format.number(total.carbs)) g")
                        LabeledContent("Lipides", value: "\(Format.number(total.fat)) g")
                    }
                }
            }
            .navigationTitle("Estimer un repas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") {
                        let service = NutritionService()
                        for item in items {
                            attempt { try service.log(item, meal: meal, day: day) }
                        }
                        dismiss()
                    }
                    .disabled(items.isEmpty)
                }
            }
            .onChange(of: picked) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { photo = image }
                    picked = nil
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker(onPick: { photo = $0 }, onClose: { showCamera = false }).ignoresSafeArea()
            }
        }
    }

    private func run() async {
        working = true
        error = nil
        defer { working = false }
        struct Body: Encodable {
            let text: String
            let image: String?
            let imageType: String?
        }
        // 1 600 px de côté au plus : assez pour reconnaître les aliments, léger à envoyer.
        let jpeg = photo.flatMap { $0.downscaled(maxSide: 1600).jpegData(compressionQuality: 0.8) }
        do {
            let estimate: MealEstimate = try await FonteAPI.send("POST", "nutrition/estimate",
                                                                 body: Body(text: text, image: jpeg?.base64EncodedString(), imageType: jpeg == nil ? nil : "image/jpeg"))
            items = estimate.items
            note = estimate.note
            estimated = true
            if items.isEmpty { error = "L'IA n'a rien reconnu. Précise les aliments et les quantités." }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Une ligne de l'estimation : l'aliment, ses grammes à corriger, et ce qu'ils donnent.
private struct ItemRow: View {
    @Binding var item: MealEstimate.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.label)
                if item.confidence == "basse" {
                    Text("à vérifier").font(.caption2.bold()).foregroundStyle(.orange)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(.orange.opacity(0.15), in: Capsule())
                }
                Spacer()
                if item.grams != nil {
                    TextField("g", value: Binding(get: { item.grams ?? 0 }, set: { item = item.scaled(to: $0) }), format: .number.precision(.fractionLength(0)))
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 60)
                        .monospacedDigit()
                    Text("g").foregroundStyle(.secondary)
                }
            }
            Text("\(Int(item.kcal)) kcal · P \(Format.number(item.protein, maxDecimals: 0)) g · G \(Format.number(item.carbs, maxDecimals: 0)) g · L \(Format.number(item.fat, maxDecimals: 0)) g")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// L'appareil photo d'iOS, pour photographier un repas.
private struct CameraPicker: UIViewControllerRepresentable {
    var onPick: (UIImage) -> Void
    var onClose: () -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onPick(image) }
            parent.onClose()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.onClose() }
    }
}

extension UIImage {
    /// La même image, son plus grand côté ramené à `maxSide` points au plus (échelle 1).
    func downscaled(maxSide: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxSide else { return self }
        let ratio = maxSide / longest
        let target = CGSize(width: (size.width * ratio).rounded(), height: (size.height * ratio).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}
