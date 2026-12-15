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

    /// La montre suit le repos : elle vibre à la fin, et affiche le compte à rebours.
    private(set) var endsAt: Date? { didSet { WatchBridge.shared.push() } }
    private(set) var total: Int = 0
    private var activity: Activity<RestActivityAttributes>?
    static let notificationID = "fonte.rest"
    /// Le son commence 3 s avant la fin.
    private static let beepLead: TimeInterval = 3
    static var beepsEnabled: Bool { UserDefaults.standard.object(forKey: "restBeeps") as? Bool ?? true }
    private var tickTask: Task<Void, Never>?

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
        scheduleTick()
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
        tickTask?.cancel()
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
        scheduleTick()
        if let activity {
            var state = activity.content.state
            state.endsAt = newEnd
            state.restSeconds = total
            Task { await activity.update(ActivityContent(state: state, staleDate: newEnd)) }
        }
    }

    func stop() {
        endsAt = nil
        tickTask?.cancel()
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

    /// « Squat · série 2/4 » : la série après le repos.
    private(set) var lastNext = ""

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

    /// Le déroulé du repos : bips 3 s avant la fin, puis fin du repos (la Live Activity reste pour « Série faite »).
    /// Pendant le repos, un son muet garde l'app éveillée écran verrouillé (`RestSound.hold`) : les bips sonnent
    /// donc à l'heure, même en mode silencieux. Si l'app a quand même été endormie, c'est la notification qui sonne.
    private func scheduleTick() {
        tickTask?.cancel()
        guard let endsAt else { return }
        let beeps = Self.beepsEnabled && endsAt.timeIntervalSinceNow > Self.beepLead + 1
        if beeps { RestSound.hold() }
        tickTask = Task { [weak self] in
            guard let self else { return }
            if beeps {
                await Self.sleep(until: endsAt.addingTimeInterval(-Self.beepLead - 0.5))
                // Encore à l'heure : l'app sonne elle-même, la notification passe sans son (pas de bips en double).
                guard !Task.isCancelled, self.endsAt == endsAt else { return }
                if endsAt.timeIntervalSinceNow > Self.beepLead + 0.2 { self.silenceNotification() }
                await Self.sleep(until: endsAt.addingTimeInterval(-Self.beepLead))
                guard !Task.isCancelled, self.endsAt == endsAt else { return }
                if endsAt.timeIntervalSinceNow > Self.beepLead - 0.5 { RestSound.play() }
            }
            await Self.sleep(until: endsAt)
            guard !Task.isCancelled, self.endsAt == endsAt else { return }
            self.endsAt = nil
            // Redessine la Live Activity : il ne reste que « Série faite ».
            if let activity = self.activity {
                Task { await activity.update(ActivityContent(state: activity.content.state, staleDate: nil)) }
            }
            try? await Task.sleep(for: .seconds(1))
            if self.endsAt == nil { RestSound.stop() }
        }
    }

    private static func sleep(until date: Date) async {
        let wait = date.timeIntervalSinceNow
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
    }

    /// La même notification, à la fin du repos et sans son : l'app éveillée joue les bips elle-même.
    private func silenceNotification() {
        guard let endsAt else { return }
        let content = UNMutableNotificationContent()
        content.title = "Repos terminé"
        content.body = lastNext.isEmpty ? "À toi." : "Série suivante : \(lastNext)"
        content.interruptionLevel = .active
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, endsAt.timeIntervalSinceNow), repeats: false)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
        center.add(UNNotificationRequest(identifier: Self.notificationID, content: content, trigger: trigger))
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

/// Le son de fin de repos. Il se mélange à la musique, et sonne même en mode silencieux.
@MainActor
enum RestSound {
    private static var player: AVAudioPlayer?
    private static var keepAlive: AVAudioPlayer?
    private static var url: URL? { Bundle.main.url(forResource: "rest-end", withExtension: "wav") }

    private static func activate() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, options: [.mixWithOthers])
        try? session.setActive(true)
    }

    /// Pendant le repos : le même son en boucle, à volume nul. Avec le mode audio d'arrière-plan (Info.plist),
    /// iOS n'endort pas l'app écran verrouillé, et elle peut jouer les bips à l'heure.
    static func hold() {
        guard keepAlive == nil, let url else { return }
        activate()
        keepAlive = try? AVAudioPlayer(contentsOf: url)
        keepAlive?.volume = 0
        keepAlive?.numberOfLoops = -1
        keepAlive?.play()
    }

    static func play() {
        guard let url else { return }
        activate()
        player = try? AVAudioPlayer(contentsOf: url)
        player?.play()
        // « Écouter » dans les réglages : on rend la main à la musique après les bips.
        if keepAlive == nil {
            Task {
                try? await Task.sleep(for: .seconds(4.2))
                if keepAlive == nil, player?.isPlaying != true { stop() }
            }
        }
    }

    static func stop() {
        guard player != nil || keepAlive != nil else { return }
        player?.stop()
        keepAlive?.stop()
        player = nil
        keepAlive = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
