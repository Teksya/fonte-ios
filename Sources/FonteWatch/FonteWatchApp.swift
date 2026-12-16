// L'app Apple Watch de Fonte : la séance au poignet. L'iPhone reste la référence (WatchConnectivity) :
// la montre affiche ce qu'il envoie, renvoie des actions, fait vibrer la fin du repos, et mesure la séance
// (séance d'entraînement Apple : fréquence cardiaque, calories, anneaux d'activité).
import SwiftUI
import WatchConnectivity
import WatchKit
import HealthKit
import FonteKit

extension ShapeStyle where Self == Color {
    /// Le bleu de Fonte, celui du site (#2563eb).
    static var fonte: Color { Color(red: 37 / 255, green: 99 / 255, blue: 235 / 255) }
}

@main
struct FonteWatchApp: App {
    @State private var model = WatchModel.shared

    var body: some Scene {
        WindowGroup {
            WatchRootView().environment(model)
        }
    }
}

@MainActor
@Observable
final class WatchModel: NSObject {
    static let shared = WatchModel()

    private(set) var state = WatchState()
    private(set) var heartRate: Double?
    private(set) var reachable = false

    private var hapticTask: Task<Void, Never>?
    private let health = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private static let cacheKey = "watchState"

    override init() {
        super.init()
        // Le dernier état reçu, pour ne pas afficher une montre vide en attendant l'iPhone.
        if let data = UserDefaults.standard.data(forKey: Self.cacheKey), let cached = try? JSONDecoder().decode(WatchState.self, from: data) {
            state = cached
        }
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    // MARK: - Actions vers l'iPhone

    func send(_ action: WatchAction, haptic: Bool = true) {
        let message = [WatchState.actionKey: action.rawValue]
        let session = WCSession.default
        if session.isReachable {
            session.sendMessage(message, replyHandler: nil) { _ in session.transferUserInfo(message) }
        } else {
            session.transferUserInfo(message)
        }
        if haptic { WKInterfaceDevice.current().play(.click) }
    }

    // MARK: - État reçu

    fileprivate func receive(_ data: Data) {
        guard let new = try? JSONDecoder().decode(WatchState.self, from: data) else { return }
        UserDefaults.standard.set(data, forKey: Self.cacheKey)
        let old = state
        state = new
        if new.restEndsAt != old.restEndsAt { scheduleRestHaptics() }
        if new.workout != nil, session == nil { startWorkoutSession() }
        if new.workout == nil, session != nil { endWorkoutSession() }
    }

    fileprivate func setReachable(_ value: Bool) { reachable = value }

    /// Trois petits tapotements les 3 dernières secondes, puis un fort à la fin du repos.
    private func scheduleRestHaptics() {
        hapticTask?.cancel()
        guard let end = state.restEndsAt, end > .now, state.restAlerts else { return }
        hapticTask = Task {
            for offset in [3.0, 2.0, 1.0] {
                await Self.sleep(until: end.addingTimeInterval(-offset))
                if Task.isCancelled { return }
                if end.timeIntervalSinceNow > offset - 0.5 { WKInterfaceDevice.current().play(.click) }
            }
            await Self.sleep(until: end)
            if Task.isCancelled { return }
            WKInterfaceDevice.current().play(.start)
        }
    }

    private static func sleep(until date: Date) async {
        let wait = date.timeIntervalSinceNow
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
    }

    // MARK: - Séance d'entraînement Apple

    func requestHealth() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        try? await health.requestAuthorization(toShare: [HKQuantityType.workoutType()],
                                               read: [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)])
    }

    /// Une vraie séance pendant toute la musculation : fréquence cardiaque continue, calories, et l'app reste
    /// éveillée poignet baissé (pour vibrer à la fin du repos).
    private func startWorkoutSession() {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        guard let session = try? HKWorkoutSession(healthStore: health, configuration: configuration) else { return }
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: health, workoutConfiguration: configuration)
        builder.delegate = self
        self.session = session
        self.builder = builder
        let start = min(state.startedAt ?? .now, .now)
        session.startActivity(with: start)
        builder.beginCollection(withStart: start) { _, _ in }
        send(.watchSessionStarted, haptic: false)
    }

    private func endWorkoutSession() {
        guard let session, let builder else { return }
        self.session = nil
        self.builder = nil
        heartRate = nil
        session.end()
        builder.endCollection(withEnd: .now) { _, _ in
            builder.finishWorkout { _, _ in
                Task { @MainActor in WatchModel.shared.send(.watchSessionEnded, haptic: false) }
            }
        }
    }

    fileprivate func setHeartRate(_ value: Double) { heartRate = value }
}

extension WatchModel: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let data = session.receivedApplicationContext[WatchState.contextKey] as? Data
        let reachable = session.isReachable
        Task { @MainActor in
            if let data { WatchModel.shared.receive(data) }
            WatchModel.shared.setReachable(reachable)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let data = applicationContext[WatchState.contextKey] as? Data else { return }
        Task { @MainActor in WatchModel.shared.receive(data) }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in WatchModel.shared.setReachable(reachable) }
    }
}

extension WatchModel: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let bpm = workoutBuilder.statistics(for: HKQuantityType(.heartRate))?
            .mostRecentQuantity()?.doubleValue(for: .count().unitDivided(by: .minute()))
        guard let bpm else { return }
        Task { @MainActor in WatchModel.shared.setHeartRate(bpm) }
    }
}

// MARK: - Écrans

struct WatchRootView: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        // Deux pages, comme l'app Exercice : la séance, puis la musique (on balaie vers la gauche).
        // Pages côte à côte et non empilées : en vertical, la couronne fait défiler les pages
        // en même temps qu'elle règle le volume de la musique.
        TabView {
            NavigationStack {
                if model.state.workout != nil {
                    WorkoutPage()
                } else {
                    IdlePage()
                }
            }
            // La lecture en cours sur l'iPhone ou la montre (Spotify, Apple Music, Deezer, podcasts…) :
            // lecture, pause, morceau suivant, volume avec la couronne. Commandes du système, aucune connexion à faire.
            NowPlayingView()
        }
        .tabViewStyle(.page)
        .task { await model.requestHealth() }
    }
}

private struct IdlePage: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Prochaine séance").font(.caption).foregroundStyle(.secondary)
                Text(model.state.nextRoutine ?? "Séance libre").font(.title3.bold())
                Button {
                    model.send(.startWorkout)
                } label: {
                    Label("Démarrer", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .tint(.fonte)
                if !model.reachable {
                    Text("L'iPhone n'est pas joignable : la séance démarrera dès qu'il le sera.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Fonte")
    }
}

private struct WorkoutPage: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let state = model.state
        TimelineView(.periodic(from: .now, by: 1)) { context in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let end = state.restEndsAt, end > context.date {
                        RestCard(end: end, total: state.restSeconds)
                    }
                    if let exercise = state.exercise {
                        Text(exercise).font(.headline).lineLimit(2)
                        HStack {
                            if let label = state.setLabel { Text(label).foregroundStyle(.secondary) }
                            Spacer()
                            if let target = state.target { Text(target).font(.title3.bold()).monospacedDigit() }
                        }
                        Button {
                            model.send(.setDone)
                        } label: {
                            Label("Série faite", systemImage: "checkmark").frame(maxWidth: .infinity)
                        }
                        .tint(.green)
                        .disabled(!state.canCompleteSet)
                    } else {
                        Text("Toutes les séries sont faites. Termine la séance sur l'iPhone.").font(.footnote)
                    }
                    HStack {
                        if let start = state.startedAt { Text(start, style: .timer).monospacedDigit() }
                        Spacer()
                        if let bpm = model.heartRate {
                            Label("\(Int(bpm))", systemImage: "heart.fill").foregroundStyle(.pink).monospacedDigit()
                        }
                    }
                    .font(.footnote)
                    Text("\(state.doneSets) série\(state.doneSets > 1 ? "s" : "") faite\(state.doneSets > 1 ? "s" : "")")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(state.workout ?? "Séance")
    }
}

private struct RestCard: View {
    @Environment(WatchModel.self) private var model
    let end: Date
    let total: Int

    var body: some View {
        let now = Date.now
        VStack(spacing: 6) {
            Text(timerInterval: now...max(end, now), countsDown: true)
                .font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                .frame(maxWidth: .infinity)
            ProgressView(timerInterval: end.addingTimeInterval(-TimeInterval(max(total, 1)))...end, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .tint(.fonte)
            HStack {
                Button("+15 s") { model.send(.addTime) }
                Button { model.send(.skipRest) } label: { Image(systemName: "forward.end.fill") }
                    .accessibilityLabel("Passer le repos")
            }
        }
        .padding(.bottom, 4)
    }
}
