// L'API du site pour l'app (docs/api-ios.md du dépôt fonte) : l'IA (coach, estimation des repas, plan de repas,
// bilans) et ses réglages. Même jeton que la synchro (trousseau). L'IA tourne sur le serveur : jamais de clé dans l'app.
import Foundation

enum FonteAPIError: LocalizedError {
    case notConnected
    case server(String)
    case status(Int)

    var errorDescription: String? {
        switch self {
        case .notConnected: "Connecte ton compte Fonte (Plus › Compte Fonte) pour utiliser l'IA."
        case .server(let message): message
        case .status(let code): "Le site a répondu par une erreur (\(code)). Réessaie plus tard."
        }
    }
}

enum FonteAPI {
    private struct ErrorBody: Decodable { let error: String }
    private struct Empty: Encodable {}

    static func get<T: Decodable>(_ path: String) async throws -> T {
        try await request("GET", path, body: Optional<Empty>.none)
    }

    static func send<T: Decodable>(_ method: String, _ path: String) async throws -> T {
        try await request(method, path, body: Optional<Empty>.none)
    }

    static func send<T: Decodable, B: Encodable>(_ method: String, _ path: String, body: B) async throws -> T {
        try await request(method, path, body: body)
    }

    private static func request<T: Decodable, B: Encodable>(_ method: String, _ path: String, body: B?) async throws -> T {
        guard let token = Keychain.token else { throw FonteAPIError.notConnected }
        var request = URLRequest(url: SyncService.server.appending(path: "api/ios/" + path))
        request.httpMethod = method
        // Le coach peut réfléchir une minute.
        request.timeoutInterval = 150
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            if status == 401 { throw FonteAPIError.server("Le site ne reconnaît plus ce téléphone. Reconnecte ton compte (Plus › Compte Fonte).") }
            if let message = try? JSONDecoder().decode(ErrorBody.self, from: data) { throw FonteAPIError.server(message.error) }
            throw FonteAPIError.status(status)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// Les dates du site (ISO 8601, avec ou sans fractions de seconde, ou « 2026-12-15 18:30:00 » en UTC).
    static func date(_ text: String?) -> Date? {
        guard let text else { return nil }
        if let date = try? Date(text, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true)) { return date }
        if let date = try? Date(text, strategy: .iso8601) { return date }
        return try? Date(text.replacingOccurrences(of: " ", with: "T") + "Z", strategy: .iso8601)
    }
}

/// Un identifiant du site : nombre ou texte.
struct APIID: Codable, Hashable, CustomStringConvertible {
    let value: String
    var description: String { value }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Int.self) { value = String(number) } else { value = try container.decode(String.self) }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }
}

// MARK: - Ce que renvoie le site

struct AIStatus: Decodable, Equatable {
    struct Usage: Decodable, Equatable {
        var used: Int
        var limit: Int?
    }
    var allowed: Bool
    var enabled: Bool
    /// Ouverte au compte, activée, et la clé est sur le serveur : on montre les fonctions IA.
    var available: Bool?
    var unlimited: Bool?
    var requested: Bool?
    var requestedAt: String?
    var model: String?
    var usage: [String: Usage]?

    var isActive: Bool { available ?? (allowed && enabled) }
}

struct CoachState: Decodable {
    var enabled: Bool?
    var messages: [CoachMessage]
    var profile: String?
    var suggestions: [String]?
    /// Le message préparé à l'inscription sur le site : à envoyer tout de suite (donné une seule fois).
    var firstAsk: String?
}

struct CoachMessage: Decodable, Identifiable, Equatable {
    var id: APIID
    var role: String
    var text: String
    var createdAt: String?
    var actions: [CoachAction]?
    var did: [String]?

    var isUser: Bool { role == "user" }
}

struct CoachAction: Decodable, Identifiable, Equatable {
    var id: APIID
    var label: String
    var summary: String?
    var status: String
    var result: String?
    var danger: Bool?
    var confirmLabel: String?

    var isPending: Bool { status == "pending" }
}

struct CoachReply: Decodable {
    var messages: [CoachMessage]?
    var message: String?
    var ok: Bool?
}

struct MealEstimate: Decodable {
    struct Item: Decodable, Identifiable, Equatable {
        var label: String
        var food: String?
        var logLabel: String?
        var grams: Double?
        var kcal: Double
        var protein: Double
        var carbs: Double
        var fat: Double
        var foodRef: String?
        var id: String { "\(label)-\(grams ?? 0)-\(kcal)" }
    }
    struct Total: Decodable, Equatable {
        var kcal: Double
        var protein: Double
        var carbs: Double
        var fat: Double
    }
    var items: [Item]
    var total: Total?
    var note: String?
}

struct ReviewText: Decodable {
    struct Fact: Decodable, Hashable {
        var label: String
        var value: String
    }
    var text: String?
    var facts: [Fact]?
    var createdAt: String?
    var weekStart: String?
}
