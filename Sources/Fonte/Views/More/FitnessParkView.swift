import SwiftUI
import CoreImage.CIFilterBuiltins

struct FitnessParkView: View {
    private var fp = FitnessParkService.shared
    @State private var emailField = FitnessParkService.shared.email
    @State private var passwordField = FitnessParkService.shared.password
    @State private var showQR = false

    var body: some View {
        Group {
            if fp.isConnected {
                connectedView
            } else {
                loginForm
            }
        }
        .navigationTitle("Fitness Park")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Connexion

    private var loginForm: some View {
        Form {
            Section {
                TextField("E-mail Fitness Park", text: $emailField)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Mot de passe", text: $passwordField)
                    .textContentType(.password)
            } footer: {
                Text("Tes identifiants restent sur ce téléphone. Aucune donnée n'est envoyée ailleurs qu'aux serveurs de Fitness Park.")
            }
            Section {
                Button {
                    fp.email = emailField
                    fp.password = passwordField
                    Task { await fp.login() }
                } label: {
                    HStack {
                        Text("Se connecter")
                        if fp.loading { Spacer(); ProgressView() }
                    }
                    .frame(maxWidth: .infinity)
                }
                .glassButton(prominent: true)
                .disabled(emailField.isEmpty || passwordField.isEmpty || fp.loading)
                .listRowBackground(Color.clear)
            }
            if let error = fp.error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red).font(.footnote)
                }
            }
            Section {
                importButton
            } footer: {
                Text("Si la connexion échoue (WAF), importe number et externalId depuis le client Python sur PC.")
            }
        }
    }

    // MARK: - Connecté

    private var connectedView: some View {
        List {
            Section {
                Button {
                    fp.generateQR()
                    showQR = true
                } label: {
                    Label("Afficher le QR code", systemImage: "qrcode")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .glassButton(prominent: true)
                .listRowBackground(Color.clear)
            } footer: {
                Text("Le QR se régénère à chaque ouverture (signature horodatée).")
            }

            Section {
                Button("Se déconnecter", role: .destructive) {
                    fp.disconnect()
                }
            }

            if let error = fp.error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red).font(.footnote)
                }
            }
        }
        .fullScreenCover(isPresented: $showQR) {
            QRFullScreen(json: fp.qrJSON ?? "")
        }
    }

    // MARK: - Import manuel (secours si le WAF bloque iOS)

    @State private var showImport = false
    @State private var manualNumber = ""
    @State private var manualExtId = ""

    private var importButton: some View {
        Button("Import manuel (depuis le client Python)") { showImport = true }
            .alert("Import manuel", isPresented: $showImport) {
                TextField("number", text: $manualNumber)
                TextField("externalId", text: $manualExtId)
                Button("Importer") {
                    fp.importCredentials(number: manualNumber, externalId: manualExtId)
                }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Lance le client Python, copie number et externalId.")
            }
    }
}

// MARK: - QR plein écran

struct QRFullScreen: View {
    let json: String
    @Environment(\.dismiss) private var dismiss
    @State private var brightness: CGFloat = 0

    var body: some View {
        ZStack {
            Color.white.ignoresSafeArea()
            VStack(spacing: 24) {
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title)
                            .foregroundStyle(.gray)
                    }
                    .padding()
                }
                Spacer()
                if let image = generateQRImage(from: json) {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(32)
                } else {
                    Text("QR indisponible").foregroundStyle(.red)
                }
                Text("Fitness Park").font(.headline).foregroundStyle(.black)
                Spacer()
            }
        }
        .onAppear {
            brightness = UIScreen.main.brightness
            UIScreen.main.brightness = 1.0
        }
        .onDisappear {
            UIScreen.main.brightness = brightness
        }
        .statusBarHidden()
    }

    private func generateQRImage(from string: String) -> UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scale = 1024.0 / output.extent.width
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
