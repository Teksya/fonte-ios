import Foundation
import CryptoKit

/// Client pour l'API privée Fitness Park — usage personnel, un seul compte.
/// Credentials stockés dans UserDefaults (pas dans le Keychain Fonte pour ne pas mélanger).
@MainActor
@Observable
final class FitnessParkService {
    static let shared = FitnessParkService()

    // MARK: - État publié

    var isConnected: Bool { !token.isEmpty }
    var qrJSON: String?
    var error: String?
    var loading = false

    // MARK: - Stockage

    private static let emailKey = "fp_email"
    private static let passwordKey = "fp_password"
    private static let tokenKey = "fp_token"
    private static let refreshTokenKey = "fp_refreshToken"
    private static let tokenExpiresKey = "fp_tokenExpires"
    private static let numberKey = "fp_number"
    private static let externalIdKey = "fp_externalId"

    var email: String {
        get { UserDefaults.standard.string(forKey: Self.emailKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: Self.emailKey) }
    }

    var password: String {
        get { UserDefaults.standard.string(forKey: Self.passwordKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: Self.passwordKey) }
    }

    private var token: String {
        get { UserDefaults.standard.string(forKey: Self.tokenKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: Self.tokenKey) }
    }

    private var refreshToken: String {
        get { UserDefaults.standard.string(forKey: Self.refreshTokenKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: Self.refreshTokenKey) }
    }

    private var tokenExpires: Date {
        get { Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: Self.tokenExpiresKey)) }
        set { UserDefaults.standard.set(newValue.timeIntervalSince1970, forKey: Self.tokenExpiresKey) }
    }

    private var number: String {
        get { UserDefaults.standard.string(forKey: Self.numberKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: Self.numberKey) }
    }

    private var externalId: String {
        get { UserDefaults.standard.string(forKey: Self.externalIdKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: Self.externalIdKey) }
    }

    // MARK: - API

    private static let base = URL(string: "https://api-bom.fitnesspark.fr")!

    private var headers: [String: String] {
        var h = [
            "X-App-Version": "13.8.0",
            "X-App-OS": "Android",
            "X-App-OS-Version": "13",
            "Accept-Language": "fr-FR",
            "Accept": "application/json",
        ]
        if !token.isEmpty {
            h["Authorization"] = "Bearer \(token)"
        }
        return h
    }

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpAdditionalHeaders = ["User-Agent": "okhttp/4.12.0"]
        return URLSession(configuration: config)
    }()

    // MARK: - Auth

    func login() async {
        loading = true
        defer { loading = false }
        error = nil
        do {
            struct LoginBody: Encodable {
                let email: String
                let password: String
                let firebase_token: String? = nil
            }
            struct LoginResponse: Decodable {
                let token: String
                let refresh_token: String?
                let expires_in: Int?
            }
            let url = Self.base.appending(path: "login/contact")
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(LoginBody(email: email, password: password))

            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(status) else {
                let body = String(data: data, encoding: .utf8) ?? ""
                throw FPError.server(status, body)
            }
            let login = try JSONDecoder().decode(LoginResponse.self, from: data)
            token = login.token
            refreshToken = login.refresh_token ?? ""
            tokenExpires = Date.now.addingTimeInterval(TimeInterval(login.expires_in ?? 3600) - 60)

            await fetchIdentificator()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func refresh() async throws {
        struct RefreshResponse: Decodable {
            let token: String
            let refresh_token: String?
            let expires_in: Int?
        }
        let url = Self.base.appending(path: "token/refresh").appending(queryItems: [.init(name: "refresh_token", value: refreshToken)])
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw FPError.server(status, String(data: data, encoding: .utf8) ?? "")
        }
        let r = try JSONDecoder().decode(RefreshResponse.self, from: data)
        token = r.token
        if let rt = r.refresh_token { refreshToken = rt }
        tokenExpires = Date.now.addingTimeInterval(TimeInterval(r.expires_in ?? 3600) - 60)
    }

    private func ensureAuth() async throws {
        guard !token.isEmpty else { throw FPError.notConnected }
        if Date.now >= tokenExpires {
            do { try await refresh() } catch { try await relogin() }
        }
    }

    private func relogin() async throws {
        await login()
        if !error.isNilOrEmpty { throw FPError.notConnected }
    }

    // MARK: - Identificateur

    private func fetchIdentificator() async {
        do {
            try await ensureAuth()
            let me: FPMe = try await get("api/me")
            guard let first = me.identificators?.first else {
                error = "Aucun identificateur sur ce compte"
                return
            }
            let ident: FPIdentificator = try await get("api/identificator/\(first.id)")
            number = ident.number
            let parts = ident.externalId.split(separator: "/")
            externalId = String(parts.last ?? "")
            generateQR()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func get<T: Decodable>(_ path: String) async throws -> T {
        let url = Self.base.appending(path: path)
        var request = URLRequest(url: url)
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw FPError.server(status, String(data: data, encoding: .utf8) ?? "")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    // MARK: - QR code

    func generateQR() {
        guard !number.isEmpty, !externalId.isEmpty else { return }
        let timestamp = Int(Date.now.timeIntervalSince1970)
        let message = "QR1+\(timestamp)+\(externalId)"
        let key = SymmetricKey(data: Data(number.utf8))
        let hmac = HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: key)
        let hex = hmac.map { String(format: "%02x", $0) }.joined()
        let sg = String(hex.prefix(6))

        struct QRPayload: Encodable {
            let id: String
            let sg: String
            let t: Int
            let v: String
        }
        let payload = QRPayload(id: externalId, sg: sg, t: timestamp, v: "QR1")
        if let data = try? JSONEncoder().encode(payload) {
            qrJSON = String(data: data, encoding: .utf8)
        }
    }

    /// Import manuel depuis le client Python (si le WAF bloque URLSession iOS).
    func importCredentials(number: String, externalId: String) {
        self.number = number
        self.externalId = externalId
        self.token = "manual"
        generateQR()
    }

    func disconnect() {
        token = ""
        refreshToken = ""
        number = ""
        externalId = ""
        qrJSON = nil
        tokenExpires = .distantPast
    }

    // MARK: - Modèles

    private struct FPMe: Decodable {
        struct Ident: Decodable { let id: Int }
        let identificators: [Ident]?
    }

    private struct FPIdentificator: Decodable {
        let number: String
        let externalId: String
    }

    enum FPError: LocalizedError {
        case notConnected
        case server(Int, String)

        var errorDescription: String? {
            switch self {
            case .notConnected: "Non connecté à Fitness Park."
            case .server(let code, let body): "Fitness Park \(code) : \(body.prefix(200))"
            }
        }
    }
}

private extension Optional where Wrapped == String {
    var isNilOrEmpty: Bool {
        switch self {
        case .none: true
        case .some(let s): s.isEmpty
        }
    }
}
