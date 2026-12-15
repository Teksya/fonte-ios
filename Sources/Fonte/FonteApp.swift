import SwiftUI
import SwiftData

@main
struct FonteApp: App {
    let container: ModelContainer
    @State private var restTimer = RestTimer()

    init() {
        do {
            container = try ModelContainer(for: Schema(FonteSchema.models))
        } catch {
            fatalError("Base locale illisible : \(error)")
        }
        Seeder.ensureCatalog(container.mainContext)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(restTimer)
                .task { await RestTimer.requestPermission() }
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    @AppStorage("onboarded") private var onboarded = false

    var body: some View {
        if onboarded {
            TabView {
                Tab("Séance", systemImage: "figure.strengthtraining.traditional") { SessionTab() }
                Tab("Historique", systemImage: "clock.arrow.circlepath") { HistoryView() }
                Tab("Progrès", systemImage: "chart.line.uptrend.xyaxis") { ProgressTab() }
                Tab("Corps", systemImage: "scalemass") { BodyView() }
            }
            .tint(.orange)
        } else {
            OnboardingView { onboarded = true }
        }
    }
}
