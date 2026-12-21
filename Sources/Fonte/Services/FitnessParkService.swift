import Foundation
import CryptoKit

/// QR code Fitness Park via le serveur Fonte (proxy).
/// Le serveur parle à l'API Fitness Park (contourne le WAF), stocke les credentials chiffrés.
/// L'app ne garde que number + externalId pour générer le QR localement (HMAC-SHA256).
@MainActor
@Observable
final class FitnessParkService {
    static let shared = FitnessParkService()

    // MARK: - État

    var isConnected: Bool { !number.isEmpty && !externalId.isEmpty }
    var qrJSON: String?
    var error: String?
    var loading = false
    var email = ""

    // MARK: - Stockage local (QR credentials seulement)

    private var number: String {
        get { UserDefaults.standard.string(forKey: "fp_number") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "fp_number") }
    }

    private var externalId: String {
        get { UserDefaults.standard.string(forKey: "fp_externalId") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "fp_externalId") }
    }

    // MARK: - Serveur Fonte

    private struct ConnectBody: Encodable {
        let email: String
        let password: String
    }
    private struct ConnectResponse: Decodable {
        let connected: Bool
        let externalId: String?
    }
    private struct QRResponse: Decodable {
        let number: String
        let externalId: String
    }
    private struct StatusResponse: Decodable {
        let connected: Bool
        let email: String?
    }
    private struct DisconnectResponse: Decodable {
        let connected: Bool
    }

    func login(email: String, password: String) async {
        loading = true
        defer { loading = false }
        error = nil
        do {
            let result: ConnectResponse = try await FonteAPI.send("POST", "fitnesspark/connect", body: ConnectBody(email: email, password: password))
            guard result.connected else { throw FPError.server(0, "Connexion refusée."); }
            self.email = email
            await fetchQRCredentials()
        } catch let e as FonteAPIError {
            self.error = e.localizedDescription
        } catch {
            self.error = error.localizedDescription
        }
    }

    func fetchQRCredentials() async {
        do {
            let qr: QRResponse = try await FonteAPI.get("fitnesspark/qr")
            number = qr.number
            externalId = qr.externalId
            generateQR()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func checkStatus() async {
        do {
            let status: StatusResponse = try await FonteAPI.get("fitnesspark/status")
            if status.connected, let e = status.email {
                email = e
                if number.isEmpty { await fetchQRCredentials() }
            }
        } catch {
            // Silencieux : pas grave si le check échoue.
        }
    }

    // MARK: - QR code (100% local)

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

    /// Import manuel si le serveur Fonte n'est pas encore déployé.
    func importCredentials(number: String, externalId: String) {
        self.number = number
        self.externalId = externalId
        generateQR()
    }

    func disconnect() async {
        do {
            let _: DisconnectResponse = try await FonteAPI.send("DELETE", "fitnesspark")
        } catch {
            // On déconnecte localement quand même.
        }
        number = ""
        externalId = ""
        email = ""
        qrJSON = nil
    }

    enum FPError: LocalizedError {
        case server(Int, String)

        var errorDescription: String? {
            switch self {
            case .server(let code, let body): "Fitness Park \(code) : \(body.prefix(200))"
            }
        }
    }
}
