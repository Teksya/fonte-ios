import SwiftUI
import UserNotifications
import FonteKit

@main
struct FonteApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var restTimer = RestTimer.shared
    @State private var health = HealthService()

    init() {
        _ = AppDatabase.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(restTimer)
                .environment(health)
                .environment(AppRouter.shared)
                .task { await RestTimer.requestPermission() }
                .task {
                    SyncService.shared.start()
                    WidgetService.start()
                    CalendarService.start()
                    WatchBridge.shared.start()
                }
                .onOpenURL { url in AppActions.open(url) }
        }
    }
}

enum AppTab: Hashable {
    case session, nutrition, progress, body, more
}

/// Où aller quand on touche une notification (noter un repas, se peser, démarrer la séance).
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()
    var tab: AppTab = .session
    var mealToLog: Meal?
    var addWeight = false
}

struct RootView: View {
    @AppStorage("onboarded") private var onboarded = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppRouter.self) private var router
    @Environment(RestTimer.self) private var timer
    @State private var whatsNew: ChangelogEntry?

    var body: some View {
        @Bindable var router = router
        Group {
            if onboarded {
                TabView(selection: $router.tab) {
                    Tab("Séance", systemImage: "figure.strengthtraining.traditional", value: AppTab.session) { SessionTab() }
                    Tab("Nutrition", systemImage: "fork.knife", value: AppTab.nutrition) { NutritionTab() }
                    Tab("Progrès", systemImage: "chart.line.uptrend.xyaxis", value: AppTab.progress) { ProgressTab() }
                    Tab("Corps", systemImage: "figure.arms.open", value: AppTab.body) { BodyTab() }
                    Tab("Plus", systemImage: "square.grid.2x2", value: AppTab.more) { MoreTab() }
                }
                .minimizingTabBar()
                // Faire défiler vers le bas ferme le clavier (en plus du bouton OK au-dessus).
                .scrollDismissesKeyboard(.interactively)
                // Le repos reste visible depuis les autres onglets (l'onglet Séance a déjà son bandeau).
                .restAccessory(isEnabled: timer.isRunning && router.tab != .session)
                .tint(.fonte)
            } else {
                OnboardingView { onboarded = true; Changelog.markSeen() }
            }
        }
        .onAppear { whatsNew = Changelog.pending(onboarded: onboarded) }
        .sheet(item: $whatsNew, onDismiss: Changelog.markSeen) { WhatsNewSheet(entry: $0) }
        .onChange(of: scenePhase) { _, phase in
            if phase != .inactive { Task { await ReminderService.refresh() } }
            if phase == .active { Task { await SyncService.shared.syncIfConnected() } }
            // Séance en cours : l'app reste éveillée pour les bips (voir RestSound). Sans séance, elle rend le son.
            let workoutActive = ((try? AppDatabase.shared.writer.read { db in try Queries.activeWorkout(db) }) ?? nil) != nil
            if phase == .active, workoutActive { RestSound.hold() }
            if phase == .background, !workoutActive { RestSound.stop() }
            if phase == .background {
                SyncService.scheduleBackgroundRefresh()
                Task { await WidgetService.refresh() }
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        ReminderService.registerCategories()
        MainActor.assumeIsolated { KeyboardDoneBar.install() }
        SyncService.registerBackgroundRefresh()
        #if APP_INTENTS
        MainActor.assumeIsolated { RestActions.register() }
        #endif
        return true
    }

    /// App ouverte : on montre quand même la bannière (fin de repos, rappels).
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        // Fin de repos avec bips : l'app ouverte les joue déjà elle-même.
        if notification.request.identifier == RestTimer.notificationID, notification.request.content.userInfo["beeps"] as? Bool == true {
            return [.banner, .list]
        }
        return [.banner, .sound, .list]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let content = response.notification.request.content
        let action = response.actionIdentifier
        let userInfo = content.userInfo
        let meal = (userInfo["meal"] as? String).flatMap(Meal.init(rawValue:))
        switch action {
        case ReminderAction.water250, ReminderAction.water500, ReminderAction.protein20:
            await ReminderService.handleBackground(action: action, userInfo: userInfo)
        case ReminderAction.startWorkout:
            await MainActor.run { AppActions.startNextWorkout() }
        default:
            // Toucher la notification, ou « Noter » : on ouvre au bon endroit.
            await MainActor.run {
                switch content.categoryIdentifier {
                case "MEAL", "PROTEIN":
                    AppRouter.shared.tab = .nutrition
                    AppRouter.shared.mealToLog = meal ?? Meal.at(.now)
                case "WATER":
                    AppRouter.shared.tab = .nutrition
                case "WEIGH":
                    AppRouter.shared.tab = .body
                    AppRouter.shared.addWeight = true
                case "TRAINING":
                    AppRouter.shared.tab = .session
                default: break
                }
            }
        }
    }
}

/// Affiche une erreur d'écriture sans planter l'app.
func attempt(_ action: () throws -> Void) {
    do { try action() } catch { print("Fonte :", error) }
}
