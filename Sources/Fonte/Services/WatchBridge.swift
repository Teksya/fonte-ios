// Le lien avec l'app Apple Watch (WatchConnectivity). L'iPhone reste la référence : il envoie à la montre la séance
// en cours, prête à afficher (`WatchState`), et la montre lui renvoie des actions (série faite, +15 s, passer, démarrer).
import Foundation
import GRDB
import WatchConnectivity
import FonteKit

@MainActor
final class WatchBridge: NSObject {
    static let shared = WatchBridge()

    /// Début de la dernière séance d'entraînement Apple lancée par la montre : l'iPhone n'en enregistre pas une deuxième.
    private(set) var lastWatchSessionStart: Date?

    private var observation: AnyDatabaseCancellable?
    private var detail: WorkoutDetail?
    private var nextRoutine: String?
    private var lastSent: WatchState?

    func start() {
        guard WCSession.isSupported(), observation == nil else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        observation = ValueObservation
            .tracking { db in
                (try Queries.activeDetail(db), try Queries.nextRoutineId(db).flatMap { try Routine.fetchOne(db, key: $0)?.name })
            }
            .start(in: AppDatabase.shared.writer, onError: { _ in }) { value in
                MainActor.assumeIsolated {
                    let bridge = WatchBridge.shared
                    bridge.detail = value.0
                    bridge.nextRoutine = value.1
                    bridge.push()
                }
            }
    }

    /// Envoie l'état à la montre s'il a changé (appelé aussi par le minuteur de repos).
    func push() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        let state = makeState()
        guard state != lastSent, let data = try? JSONEncoder().encode(state) else { return }
        lastSent = state
        try? session.updateApplicationContext([WatchState.contextKey: data])
    }

    private func makeState() -> WatchState {
        let timer = RestTimer.shared
        var state = WatchState(nextRoutine: nextRoutine, restAlerts: RestTimer.beepsEnabled)
        guard let detail else { return state }
        state.workout = detail.workout.name
        state.startedAt = detail.workout.startedAt
        state.doneSets = detail.entries.flatMap(\.sets).filter(\.isDone).count
        if timer.isRunning, let endsAt = timer.endsAt {
            state.restEndsAt = endsAt
            state.restSeconds = timer.total
        }
        if let current = RestActions.currentSet(in: detail) {
            let working = current.entry.workingSets
            state.exercise = current.entry.exercise.name
            if let index = working.firstIndex(where: { $0.id == current.set.id }) {
                state.setLabel = "Série \(index + 1)/\(working.count)"
            } else {
                state.setLabel = "Échauffement"
            }
            state.target = Format.set(kind: current.entry.kind, weight: current.set.weight, reps: current.set.reps)
            state.canCompleteSet = true
        }
        return state
    }

    private func perform(_ action: WatchAction) {
        switch action {
        case .startWorkout: AppActions.startNextWorkout()
        case .setDone: RestActions.perform(.setDone)
        case .addTime: RestActions.perform(.addTime)
        case .skipRest: RestActions.perform(.skip)
        case .watchSessionStarted: lastWatchSessionStart = .now
        case .watchSessionEnded: break
        }
        push()
    }

    private func resend() {
        lastSent = nil
        push()
    }
}

extension WatchBridge: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in WatchBridge.shared.resend() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in WatchBridge.shared.resend() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handle(message[WatchState.actionKey] as? String)
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        handle(message[WatchState.actionKey] as? String)
        replyHandler([:])
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        handle(userInfo[WatchState.actionKey] as? String)
    }

    nonisolated private func handle(_ raw: String?) {
        guard let raw, let action = WatchAction(rawValue: raw) else { return }
        Task { @MainActor in WatchBridge.shared.perform(action) }
    }
}
