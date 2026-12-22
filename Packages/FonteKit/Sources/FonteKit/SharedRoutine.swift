// Une séance type à partager par lien ou QR code. Tout est dans le lien : rien n'est envoyé à un serveur.
import Foundation

public struct SharedRoutine: Codable, Hashable, Sendable, Identifiable {
    public struct Item: Codable, Hashable, Sendable {
        public var name: String
        public var muscle: Muscle
        public var equipment: Equipment
        public var kind: ExerciseKind
        public var sets: Int
        public var repMin: Int
        public var repMax: Int
        public var rest: Int
        public var superset: String?

        // Des clés courtes : le lien doit tenir dans un QR code.
        enum CodingKeys: String, CodingKey {
            case name = "n", muscle = "m", equipment = "e", kind = "k", sets = "s", repMin = "a", repMax = "b", rest = "r", superset = "u"
        }

        public init(name: String, muscle: Muscle, equipment: Equipment, kind: ExerciseKind, sets: Int, repMin: Int, repMax: Int, rest: Int,
                    superset: String? = nil) {
            self.name = name; self.muscle = muscle; self.equipment = equipment; self.kind = kind
            self.sets = sets; self.repMin = repMin; self.repMax = repMax; self.rest = rest; self.superset = superset
        }
    }

    public var version = 1
    public var name: String
    public var items: [Item]
    public var id: String { code }

    enum CodingKeys: String, CodingKey { case version = "v", name = "n", items = "i" }

    public init(name: String, items: [Item]) { self.name = name; self.items = items }

    /// La séance type en base64 « pour URL ».
    public var code: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self) else { return "" }
        return data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Relit un code reçu. Il vient de n'importe où : tout est borné, et un code abîmé ou vide donne nil.
    public init?(code: String) {
        guard code.count <= 20_000 else { return nil }
        var text = code.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while text.count % 4 != 0 { text += "=" }
        guard let data = Data(base64Encoded: text), let raw = try? JSONDecoder().decode(SharedRoutine.self, from: data), raw.version == 1 else { return nil }
        let items = raw.items.prefix(30).compactMap { item -> Item? in
            var clean = item
            clean.name = Self.line(item.name, max: 80)
            guard !clean.name.isEmpty else { return nil }
            clean.sets = min(10, max(1, item.sets))
            clean.repMin = min(600, max(1, item.repMin))
            clean.repMax = min(600, max(clean.repMin, item.repMax))
            clean.rest = min(600, max(0, item.rest))
            if let letter = item.superset, !["A", "B", "C", "D"].contains(letter) { clean.superset = nil }
            return clean
        }
        guard !items.isEmpty else { return nil }
        let name = Self.line(raw.name, max: 80)
        self.init(name: name.isEmpty ? "Séance partagée" : name, items: items)
    }

    /// Une seule ligne, sans espaces autour, à la longueur voulue.
    private static func line(_ text: String, max: Int) -> String {
        String(text.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces).prefix(max))
    }
}
