// Les fonctions du site qui demandent le serveur (coach IA, estimation des repas, plan de repas, réglages de l'IA,
// mes données, profil public) : la page du site, ouverte dans l'app. La connexion au site est gardée (cookies de WebKit),
// on ne se connecte qu'une fois.
import SwiftUI
import WebKit

/// Une page de fonte.nullpoint.fr dans l'app, avec la barre de chargement et l'ouverture dans Safari.
struct SitePage: View {
    let title: String
    /// Chemin sur le site, par exemple « app/coach ».
    let path: String

    @State private var progress: Double = 0
    @State private var reload = 0

    private var url: URL { SyncService.server.appending(path: path) }

    var body: some View {
        WebView(url: url, progress: $progress, reload: reload)
            .ignoresSafeArea(edges: .bottom)
            .overlay(alignment: .top) {
                if progress < 1 {
                    ProgressView(value: progress).tint(.fonte).progressViewStyle(.linear)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { reload += 1 } label: { Label("Recharger", systemImage: "arrow.clockwise") }
                    Link(destination: url) { Label("Ouvrir dans Safari", systemImage: "safari") }
                }
            }
    }
}

private struct WebView: UIViewRepresentable {
    let url: URL
    @Binding var progress: Double
    let reload: Int

    func makeCoordinator() -> Coordinator { Coordinator(progress: $progress) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        // Cookies du site gardés d'une ouverture à l'autre : on reste connecté.
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.allowsBackForwardNavigationGestures = true
        view.navigationDelegate = context.coordinator
        context.coordinator.observe(view)
        view.load(URLRequest(url: url))
        context.coordinator.lastReload = reload
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        if context.coordinator.lastReload != reload {
            context.coordinator.lastReload = reload
            view.reload()
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        @Binding var progress: Double
        var lastReload = 0
        private var observation: NSKeyValueObservation?

        init(progress: Binding<Double>) { _progress = progress }

        func observe(_ view: WKWebView) {
            observation = view.observe(\.estimatedProgress, options: [.new]) { [weak self] view, _ in
                let value = view.estimatedProgress
                DispatchQueue.main.async { self?.progress = value }
            }
        }

        /// Les liens vers d'autres sites (sources, mentions) s'ouvrent dans Safari ; le site Fonte reste dans l'app.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = action.request.url, let host = url.host() else { return .allow }
            if url.scheme == "fonte" || (action.navigationType == .linkActivated && host != SyncService.server.host()) {
                _ = await UIApplication.shared.open(url)
                return .cancel
            }
            return .allow
        }
    }
}

/// Réglages de l'IA : ce que l'app montre, et l'accès de ton compte (sur le site).
struct AISettingsView: View {
    @AppStorage("aiFeatures") private var aiFeatures = true

    var body: some View {
        Form {
            Section {
                Toggle("Fonctions IA dans l'app", isOn: $aiFeatures)
            } footer: {
                Text("Montre ou cache le coach IA, l'estimation des repas et le plan de repas dans l'app. Les chiffres de référence (1RM, charges proposées, besoins) viennent toujours du calcul, jamais de l'IA.")
            }
            Section {
                NavigationLink { SitePage(title: "Réglages", path: "app/reglages") } label: {
                    Label("Activer ou couper l'IA sur mon compte", systemImage: "person.badge.key")
                }
            } footer: {
                Text("Sur ton compte du site : activer ou couper les fonctions IA, demander l'accès, voir ce que tu as utilisé aujourd'hui. Connecte-toi une fois, l'app s'en souvient.")
            }
        }
        .navigationTitle("Intelligence artificielle")
    }
}
