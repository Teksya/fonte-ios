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
        // Restes d'une ancienne version (carte de salle de sport, retirée) : on les efface du téléphone.
        for key in ["fp_number", "fp_externalId"] { UserDefaults.standard.removeObject(forKey: key) }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(restTimer)
                .environment(health)
                .environment(AppRouter.shared)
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
    /// Une séance type reçue par lien ou QR code, à accepter ou non.
    var sharedRoutine: SharedRoutine?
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
        // Les notifications se demandent une fois l'accueil passé, pas par-dessus le premier écran.
        .task(id: onboarded) { if onboarded { await RestTimer.requestPermission() } }
        .sheet(item: $whatsNew, onDismiss: Changelog.markSeen) { WhatsNewSheet(entry: $0) }
        // Après l'accueil seulement : y choisir un programme archive les séances types déjà là.
        // Posée sur l'écran du dessus : une feuille SwiftUI de la racine ne s'ouvre pas si un onglet en montre déjà une.
        .task(id: onboarded && whatsNew == nil ? router.sharedRoutine : nil) {
            guard onboarded, whatsNew == nil, let shared = self.router.sharedRoutine else { return }
            // Le temps que l'app passe au premier plan, ou que la feuille des nouveautés se ferme.
            try? await Task.sleep(for: .milliseconds(700))
            guard let top = await TopScreen.ready(), !Task.isCancelled else { return }
            self.router.sharedRoutine = nil
            top.present(UIHostingController(rootView: ReceivedRoutineView(shared: shared).tint(.fonte)), animated: true)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .inactive { Task { await ReminderService.refresh() } }
            if phase == .active { Task { await SyncService.shared.syncIfConnected() } }
            // Le son ne tourne que pendant un repos (voir RestSound) : un repos en cours le garde, sinon on le rend.
            if phase == .active, RestTimer.shared.isRunning { RestSound.hold() }
            if phase == .background, !RestTimer.shared.isRunning { RestSound.stop() }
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

/// Lance une écriture ; si elle échoue, le dit à l'écran sans planter l'app.
func attempt(_ action: () throws -> Void) {
    do { try action() } catch {
        print("Fonte :", error)
        let message = error.localizedDescription
        Task { @MainActor in
            // Beaucoup d'écrans se ferment juste après l'écriture : on attend la fin de l'animation, sinon l'alerte part avec eux.
            try? await Task.sleep(for: .milliseconds(700))
            FailureAlert.show(message)
        }
    }
}

/// L'écran du dessus, feuille ouverte ou non.
@MainActor
enum TopScreen {
    /// Attend que l'app soit au premier plan : un lien ou une notification arrive juste avant. Nil après 5 s.
    static func ready() async -> UIViewController? {
        for _ in 0..<25 {
            if let top = current { return top }
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return nil }
        }
        return nil
    }

    private static var current: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }),
              var top = scene.keyWindow?.rootViewController else { return nil }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}

/// Une alerte posée sur l'écran du dessus (une alerte SwiftUI de la racine resterait derrière une feuille ouverte).
@MainActor
enum FailureAlert {
    static func show(_ message: String, title: String = String(localized: "Modification non enregistrée")) {
        Task {
            guard let top = await TopScreen.ready(), !(top is UIAlertController) else { return }
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            top.present(alert, animated: true)
        }
    }
}
