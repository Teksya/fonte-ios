import SwiftUI
import WebKit
import GRDB
import FonteKit

// Le corps 3D du site : chaque muscle coloré selon ses séries de travail par semaine (repère 10 à 20).
// La scène three.js et le modèle sont livrés avec l'app (Resources/MuscleMap), servis par un schéma d'URL local :
// rien ne passe par le réseau. La période, la liste et la légende sont en SwiftUI.

struct MuscleLoad: Identifiable, Hashable {
    let muscle: Muscle
    let perWeek: Double
    var id: Muscle { muscle }

    /// Muscles vus de dos : le corps se retourne quand on en choisit un.
    var isBack: Bool { [.dos, .triceps, .ischios, .fessiers, .mollets, .lombaires].contains(muscle) }

    /// Les paliers du site, sans dégradé : chaque couleur a un sens.
    var color: Color { MuscleLoad.color(perWeek) }
    static func color(_ sets: Double) -> Color {
        switch sets {
        case 21...: Color(red: 0.976, green: 0.451, blue: 0.086)   // #f97316, au-dessus du repère
        case 10...: Color(red: 0.145, green: 0.388, blue: 0.922)   // #2563eb, dans le repère
        case 0.01...: Color(red: 0.576, green: 0.773, blue: 0.992) // #93c5fd, peu
        default: Color(red: 0.549, green: 0.584, blue: 0.639)      // #8c95a3, pas travaillé
        }
    }
    static let steps: [(label: String, hint: String, sets: Double)] = [
        ("0", "pas travaillé", 0), ("1 à 9", "peu", 1), ("10 à 20", "dans le repère", 10), ("Plus de 20", "au-dessus", 21),
    ]
}

extension Queries {
    /// Séries de travail faites par muscle sur les `days` derniers jours, ramenées à une semaine (comme le site).
    static func muscleLoads(days: Int, _ db: Database) throws -> [MuscleLoad] {
        let since = Date.now.addingTimeInterval(-Double(days) * 86_400)
        let rows = try Row.fetchAll(db, sql: """
            SELECT exercise.muscle AS muscle, COUNT(*) AS n
            FROM workoutSet
            JOIN workoutEntry ON workoutEntry.id = workoutSet.entryId
            JOIN workout ON workout.id = workoutEntry.workoutId
            JOIN exercise ON exercise.id = workoutEntry.exerciseId
            WHERE workoutSet.isDone = 1 AND workoutSet.type <> 'warmup'
              AND COALESCE(workoutSet.doneAt, workout.startedAt) >= ?
            GROUP BY exercise.muscle
            """, arguments: [since])
        var counts: [Muscle: Int] = [:]
        for row in rows {
            if let muscle = Muscle(rawValue: row["muscle"]) { counts[muscle] = row["n"] }
        }
        return Muscle.allCases.filter { $0 != .cardio && $0 != .autre }.map { muscle in
            let perWeek = (Double(counts[muscle] ?? 0) * 7 / Double(days) * 10).rounded() / 10
            return MuscleLoad(muscle: muscle, perWeek: perWeek)
        }
    }
}

/// La section « Muscles travaillés » de Progrès : période, corps 3D, liste.
struct MuscleBodySection: View {
    @AppStorage("muscleBodyDays") private var days = 7
    @State private var loads = LiveQuery<[MuscleLoad]>([]) { db in try Queries.muscleLoads(days: 7, db) }
    @State private var selected: Muscle?

    var body: some View {
        Section {
            Picker("Période", selection: $days) {
                Text("7 jours").tag(7)
                Text("14 jours").tag(14)
                Text("4 semaines").tag(28)
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)

            MuscleBodyScene(loads: loads.value, selected: $selected)
                .frame(height: 380)
                .listRowInsets(EdgeInsets())
                .overlay(alignment: .bottomLeading) {
                    if let selected, let load = loads.value.first(where: { $0.muscle == selected }) {
                        Text("\(selected.label) · \(Self.describe(load.perWeek))")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(.regularMaterial, in: Capsule())
                            .padding(10)
                    }
                }

            ForEach(loads.value.sorted { $0.perWeek > $1.perWeek }) { load in
                Button {
                    selected = selected == load.muscle ? nil : load.muscle
                } label: {
                    HStack {
                        Circle().fill(load.color).frame(width: 10, height: 10)
                        Text(load.muscle.label).foregroundStyle(.primary)
                        Spacer()
                        Text(Format.number(load.perWeek)).monospacedDigit().foregroundStyle(.secondary)
                        if selected == load.muscle { Image(systemName: "checkmark").foregroundStyle(.fonte) }
                    }
                }
            }

            HStack(spacing: 6) {
                ForEach(MuscleLoad.steps, id: \.label) { step in
                    VStack(alignment: .leading, spacing: 2) {
                        Capsule().fill(MuscleLoad.color(step.sets)).frame(height: 5)
                        Text(step.label).font(.caption2.weight(.semibold))
                        Text(step.hint).font(.caption2).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } header: {
            Text("Muscles travaillés")
        } footer: {
            Text("Séries de travail par semaine, repère 10 à 20 par muscle. Fais glisser pour tourner, touche un muscle pour le voir. Modèle 3D : Z-Anatomy / BodyParts3D, adapté par Gymmetry (CC BY-SA 4.0).")
        }
        .task(id: days) { follow(days) }
    }

    private func follow(_ days: Int) {
        loads = LiveQuery<[MuscleLoad]>(loads.value) { db in try Queries.muscleLoads(days: days, db) }
    }

    static func describe(_ perWeek: Double) -> String {
        perWeek == 0 ? "pas travaillé" : "\(Format.number(perWeek)) série\(perWeek >= 2 ? "s" : "") / semaine"
    }
}

/// La scène 3D : une vue web locale avec three.js.
struct MuscleBodyScene: UIViewRepresentable {
    let loads: [MuscleLoad]
    @Binding var selected: Muscle?

    func makeCoordinator() -> Coordinator { Coordinator(selected: $selected) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(BundleSchemeHandler(), forURLScheme: BundleSchemeHandler.scheme)
        configuration.userContentController.add(context.coordinator, name: "body")
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.scrollView.isScrollEnabled = false
        view.scrollView.bounces = false
        context.coordinator.view = view
        if let url = URL(string: "\(BundleSchemeHandler.scheme)://app/index.html") { view.load(URLRequest(url: url)) }
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.selected = $selected
        context.coordinator.show(loads: loads, selected: selected)
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "body")
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler {
        var selected: Binding<Muscle?>
        weak var view: WKWebView?
        private var ready = false
        private var pendingLoads: [MuscleLoad] = []
        private var pendingSelection: Muscle?
        private var sentLoads: [MuscleLoad]?
        private var sentSelection: Muscle??

        init(selected: Binding<Muscle?>) { self.selected = selected }

        func show(loads: [MuscleLoad], selected: Muscle?) {
            pendingLoads = loads
            pendingSelection = selected
            flush()
        }

        private func flush() {
            guard ready, let view else { return }
            if sentLoads != pendingLoads {
                sentLoads = pendingLoads
                let list = pendingLoads.map { ["key": $0.muscle.rawValue, "perWeek": $0.perWeek] as [String: Any] }
                if let data = try? JSONSerialization.data(withJSONObject: list), let json = String(data: data, encoding: .utf8) {
                    view.evaluateJavaScript("FonteBody.setData(\(json))")
                }
            }
            if sentSelection != .some(pendingSelection) {
                sentSelection = .some(pendingSelection)
                let back = pendingLoads.first { $0.muscle == pendingSelection }?.isBack ?? false
                let key = pendingSelection.map { "'\($0.rawValue)'" } ?? "null"
                view.evaluateJavaScript("FonteBody.select(\(key), \(back))")
            }
        }

        nonisolated func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            let body = message.body as? [String: Any]
            let type = body?["type"] as? String
            let key = body?["key"] as? String
            MainActor.assumeIsolated {
                switch type {
                case "ready":
                    ready = true
                    sentLoads = nil
                    sentSelection = nil
                    flush()
                case "pick":
                    let muscle = key.flatMap(Muscle.init(rawValue:))
                    pendingSelection = muscle
                    sentSelection = .some(muscle)
                    selected.wrappedValue = muscle
                default:
                    break
                }
            }
        }
    }
}

/// Sert les fichiers de Resources/MuscleMap (modules JavaScript, modèle) sous `fonte-body://app/…`.
final class BundleSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "fonte-body"

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url,
              let root = Bundle.main.url(forResource: "MuscleMap", withExtension: nil) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let path = url.path.split(separator: "/").filter { $0 != ".." }.joined(separator: "/")
        let file = root.appending(path: path.isEmpty ? "index.html" : path)
        guard let data = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let type = switch file.pathExtension {
        case "html": "text/html; charset=utf-8"
        case "js": "text/javascript; charset=utf-8"
        case "glb": "model/gltf-binary"
        default: "application/octet-stream"
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": type, "Content-Length": "\(data.count)"])!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}
