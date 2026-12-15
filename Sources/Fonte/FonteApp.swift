import SwiftUI
import FonteKit

@main
struct FonteApp: App {
    @State private var restTimer = RestTimer()
    @State private var health = HealthService()

    init() {
        _ = AppDatabase.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(restTimer)
                .environment(health)
                .task { await RestTimer.requestPermission() }
        }
    }
}

struct RootView: View {
    @AppStorage("onboarded") private var onboarded = false

    var body: some View {
        if onboarded {
            TabView {
                Tab("Séance", systemImage: "figure.strengthtraining.traditional") { SessionTab() }
                Tab("Nutrition", systemImage: "fork.knife") { NutritionTab() }
                Tab("Progrès", systemImage: "chart.line.uptrend.xyaxis") { ProgressTab() }
                Tab("Historique", systemImage: "clock.arrow.circlepath") { HistoryView() }
                Tab("Moi", systemImage: "person.crop.circle") { MeTab() }
            }
            .tint(.orange)
        } else {
            OnboardingView { onboarded = true }
        }
    }
}

/// Affiche une erreur d'écriture sans planter l'app.
func attempt(_ action: () throws -> Void) {
    do { try action() } catch { print("Fonte :", error) }
}
