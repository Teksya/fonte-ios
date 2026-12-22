import SwiftUI
import CoreImage.CIFilterBuiltins
import GRDB
import FonteKit

// Partager une séance type, et recevoir celle d'un autre. Toute la séance tient dans le lien (FonteKit/SharedRoutine.swift) :
// rien n'est envoyé. Le QR code ouvre l'app directement ; le lien passe par une page du site, après un « # » que le
// navigateur n'envoie pas au serveur.

extension SharedRoutine {
    init(_ detail: RoutineDetail) {
        self.init(name: detail.routine.name, items: detail.items.map { pair in
            let repMin = pair.item.repMin ?? pair.exercise.repMin
            return Item(name: pair.exercise.name, muscle: pair.exercise.muscle, equipment: pair.exercise.equipment, kind: pair.exercise.kind,
                        sets: pair.item.sets, repMin: repMin, repMax: max(repMin, pair.item.repMax ?? pair.exercise.repMax),
                        rest: pair.item.restSeconds ?? pair.exercise.restSeconds, superset: pair.item.superset)
        })
    }

    /// `fonte://partage?s=…` : ouvre l'app.
    var appLink: String { "fonte://partage?s=\(code)" }

    /// `https://fonte.nullpoint.fr/partage#…` : lisible partout, avec un bouton pour ouvrir l'app.
    var webLink: URL? {
        var parts = URLComponents(url: SyncService.server.appending(path: "partage"), resolvingAgainstBaseURL: false)
        parts?.fragment = code
        return parts?.url
    }

    /// Lit un lien `fonte://partage?s=…`.
    init?(link: URL) {
        guard let code = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "s" })?.value else { return nil }
        self.init(code: code)
    }
}

/// La feuille « Partager » d'une séance type : le QR code à montrer, et le lien à envoyer.
struct ShareRoutineView: View {
    @Environment(\.dismiss) private var dismiss
    let shared: SharedRoutine
    @State private var qr: UIImage?

    init(detail: RoutineDetail) { shared = SharedRoutine(detail) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let qr {
                        Image(uiImage: qr)
                            .interpolation(.none).resizable().scaledToFit()
                            .padding(16)
                            // Fond blanc même en mode sombre : sinon l'appareil photo ne lit pas le code.
                            .background(.white, in: .rect(cornerRadius: 20))
                            .frame(maxWidth: 320)
                            .accessibilityLabel("QR code de la séance type")
                        Text("À scanner avec l'appareil photo d'un iPhone qui a Fonte.").font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        Text("Cette séance type est trop longue pour un QR code. Envoie plutôt le lien.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let link = shared.webLink {
                        ShareLink(item: link, subject: Text(shared.name)) {
                            Label("Envoyer le lien", systemImage: "square.and.arrow.up").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .glassButton(prominent: true)
                        .tint(.fonteFill)
                    }
                    Text("Le lien contient les exercices, séries, répétitions et repos. Ni tes charges, ni tes notes.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding()
            }
            .navigationTitle(shared.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .onAppear { if qr == nil { qr = Self.qrCode(shared.appLink) } }
        }
    }

    /// Nil si le texte dépasse ce qu'un écran de téléphone peut montrer de lisible.
    private static func qrCode(_ text: String) -> UIImage? {
        guard text.utf8.count <= 2_000 else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "L"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}

/// Une séance type reçue : on la montre, et elle n'est ajoutée qu'après accord.
struct ReceivedRoutineView: View {
    @Environment(\.dismiss) private var dismiss
    let shared: SharedRoutine

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(shared.items.enumerated()), id: \.offset) { _, item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                            Text("\(item.sets) × \(item.repMin)–\(item.repMax) \(item.kind.columns.reps) · repos \(Format.clock(item.rest))")
                                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                } header: {
                    Text(shared.name)
                } footer: {
                    Text("Elle se place à la fin de ta rotation. Les exercices que tu n'as pas sont ajoutés à ta bibliothèque.")
                }
            }
            .navigationTitle("Séance type reçue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") {
                        attempt { try WorkoutService().install(shared) }
                        AppRouter.shared.tab = .session
                        dismiss()
                    }
                }
            }
        }
    }
}

extension WorkoutService {
    /// Un nom libre dans la rotation : la synchro rapproche les séances types par leur nom, un doublon reçoit un numéro.
    static func freeRoutineName(_ wanted: String, _ db: Database) throws -> String {
        let taken = try Set(String.fetchAll(db, sql: "SELECT name FROM routine WHERE isArchived = 0").map { $0.lowercased() })
        var name = wanted
        var number = 2
        while taken.contains(name.lowercased()) {
            name = "\(wanted) (\(number))"
            number += 1
        }
        return name
    }

    /// Ajoute une séance type reçue à la fin de la rotation. Un exercice se reconnaît à son nom ; archivé, il revient ;
    /// inconnu, il vient du catalogue, sinon du lien.
    func install(_ shared: SharedRoutine) throws {
        try database.writer.write { db in
            var known: [String: Exercise] = [:]
            for exercise in try Exercise.order(sql: "isArchived DESC").fetchAll(db) { known[exercise.name.lowercased()] = exercise }
            let last = try Int.fetchOne(db, sql: "SELECT MAX(sort) FROM routine WHERE isArchived = 0") ?? -1
            var routine = Routine(name: try Self.freeRoutineName(shared.name, db), sort: last + 1)
            try routine.insert(db)
            for (index, item) in shared.items.enumerated() {
                let key = item.name.lowercased()
                var exercise = known[key] ?? Catalog.exercise(named: item.name).map { Exercise(template: $0) }
                    ?? Exercise(name: item.name, muscle: item.muscle, equipment: item.equipment, kind: item.kind,
                                restSeconds: item.rest, repMin: item.repMin, repMax: item.repMax, incrementKg: 2.5)
                if exercise.id == nil {
                    try exercise.insert(db)
                } else if exercise.isArchived {
                    exercise.isArchived = false
                    try exercise.update(db)
                }
                known[key] = exercise
                guard let routineId = routine.id, let exerciseId = exercise.id else { continue }
                var line = RoutineItem(routineId: routineId, exerciseId: exerciseId, sort: index, sets: item.sets,
                                       repMin: item.repMin, repMax: item.repMax, restSeconds: item.rest, superset: item.superset)
                try line.insert(db)
            }
        }
    }
}
