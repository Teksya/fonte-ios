// Le minuteur de repos : compte à rebours dans l'app, notification locale à la fin (même app fermée, sans réseau),
// et Live Activity sur l'écran verrouillé et la Dynamic Island.
// Trois bips puis un long (`rest-end.wav`) annoncent la fin : le long tombe pile à la fin du repos.
import ActivityKit
import AVFoundation
import Foundation
import UIKit
import Observation
import UserNotifications
import FonteKit

@MainActor
@Observable
final class RestTimer {
    /// Un seul minuteur : l'app et les boutons de la Live Activity agissent sur le même.
    static let shared = RestTimer()

    private(set) var endsAt: Date?
    private(set) var total: Int = 0
    private var activity: Activity<RestActivityAttributes>?
    static let notificationID = "fonte.rest"
    /// Le son commence 3 s avant la fin.
    private static let beepLead: TimeInterval = 3
    static var beepsEnabled: Bool { UserDefaults.standard.object(forKey: "restBeeps") as? Bool ?? true }
    private var beepTask: Task<Void, Never>?

    var isRunning: Bool { (endsAt ?? .distantPast) > .now }
    func remaining(at date: Date = .now) -> Int { max(0, Int((endsAt ?? date).timeIntervalSince(date).rounded(.up))) }

    static func requestPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    /// Lance (ou relance) le repos.
    func start(_ plan: RestPlan, workout: Workout) {
        guard plan.seconds > 0 else { stop(); return }
        total = plan.seconds
        endsAt = Date.now.addingTimeInterval(TimeInterval(plan.seconds))
        scheduleNotification(next: plan.label)
        scheduleBeeps()
        let state = RestActivityAttributes.ContentState(endsAt: endsAt!, restSeconds: plan.seconds, nextLabel: plan.label,
                                                        nextTarget: plan.target, nextSetId: plan.nextSetId)
        Task { await show(state, workout: workout) }
    }

    /// L'app relancée par un bouton de la Live Activity : on reprend le repos affiché.
    func restoreFromActivity() {
        guard endsAt == nil, let current = Activity<RestActivityAttributes>.activities.first else { return }
        activity = current
        let state = current.content.state
        if state.endsAt > .now { endsAt = state.endsAt }
        total = state.restSeconds
        lastNext = state.nextLabel
    }

    /// La série que « Série faite » doit cocher.
    var nextSetId: Int64? { activity?.content.state.nextSetId }

    /// « Passer » : le repos s'arrête, mais la Live Activity reste pour cocher la série suivante.
    func skip() {
        endsAt = nil
        beepTask?.cancel()
        RestSound.stop()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
        if let activity {
            var state = activity.content.state
            state.endsAt = .now
            Task { await activity.update(ActivityContent(state: state, staleDate: nil)) }
        }
    }

    /// +15 s / −15 s.
    func adjust(by seconds: Int) {
        guard let endsAt, isRunning else { return }
        let newEnd = endsAt.addingTimeInterval(TimeInterval(seconds))
        guard newEnd > .now else { stop(); return }
        self.endsAt = newEnd
        total = max(total + seconds, 1)
        scheduleNotification(next: nil)
        scheduleBeeps()
        if let activity {
            var state = activity.content.state
            state.endsAt = newEnd
            state.restSeconds = total
            Task { await activity.update(ActivityContent(state: state, staleDate: newEnd)) }
        }
    }

    func stop() {
        endsAt = nil
        beepTask?.cancel()
        RestSound.stop()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
        endActivity()
    }

    /// Fin de séance : plus de minuteur ni de Live Activity.
    func endAll() {
        stop()
        for activity in Activity<RestActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    // MARK: -

    private var lastNext = ""

    private func scheduleNotification(next: String?) {
        if let next { lastNext = next }
        guard let endsAt else { return }
        let content = UNMutableNotificationContent()
        content.title = "Repos terminé"
        content.body = lastNext.isEmpty ? "À toi." : "Série suivante : \(lastNext)"
        content.interruptionLevel = .active
        // Avec les bips, la notification part 3 s avant la fin pour que le bip long tombe à la fin.
        let beeps = Self.beepsEnabled && endsAt.timeIntervalSinceNow > Self.beepLead + 1
        content.sound = beeps ? UNNotificationSound(named: UNNotificationSoundName("rest-end.wav")) : .default
        content.userInfo = ["beeps": beeps]
        let fireIn = endsAt.timeIntervalSinceNow - (beeps ? Self.beepLead : 0)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, fireIn), repeats: false)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
        center.add(UNNotificationRequest(identifier: Self.notificationID, content: content, trigger: trigger))
    }

    /// App ouverte : on joue les bips nous-mêmes (par-dessus la musique, même en mode silencieux).
    /// App en arrière-plan : c'est la notification qui sonne, et on ne rejoue rien en retard au retour.
    private func scheduleBeeps() {
        beepTask?.cancel()
        guard let endsAt, Self.beepsEnabled else { return }
        beepTask = Task { [weak self] in
            let wait = endsAt.timeIntervalSinceNow - Self.beepLead
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled, let self, self.endsAt == endsAt,
                  UIApplication.shared.applicationState == .active,
                  endsAt.timeIntervalSinceNow > Self.beepLead - 0.5 else { return }
            RestSound.play()
            try? await Task.sleep(for: .seconds(Self.beepLead))
            guard !Task.isCancelled else { return }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    private func show(_ state: RestActivityAttributes.ContentState, workout: Workout) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let content = ActivityContent(state: state, staleDate: state.endsAt)
        // Une seule Live Activity : on reprend celle qui est déjà affichée (app relancée entre-temps).
        activity = activity ?? Activity<RestActivityAttributes>.activities.first
        if let activity, activity.activityState == .active {
            await activity.update(content)
        } else {
            let attributes = RestActivityAttributes(workoutName: workout.name, startedAt: workout.startedAt)
            activity = try? Activity.request(attributes: attributes, content: content)
        }
    }

    private func endActivity() {
        guard let activity else { return }
        self.activity = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}

/// Le son de fin de repos, joué par l'app ouverte. La musique baisse le temps des bips, puis reprend.
@MainActor
enum RestSound {
    private static var player: AVAudioPlayer?

    static func play() {
        guard let url = Bundle.main.url(forResource: "rest-end", withExtension: "wav") else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, options: [.duckOthers])
        try? session.setActive(true)
        player = try? AVAudioPlayer(contentsOf: url)
        player?.play()
        Task {
            try? await Task.sleep(for: .seconds(4.2))
            if player?.isPlaying != true { stop() }
        }
    }

    static func stop() {
        guard player != nil else { return }
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
