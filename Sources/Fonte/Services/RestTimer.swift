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
        RestSound.release()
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
        RestSound.release()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
        endActivity()
    }

    /// Fin de séance : plus de minuteur ni de Live Activity.
    func endAll() {
        stop()
        // Plus de séance : on rend le son (et la main à la musique), l'app peut s'endormir.
        RestSound.stop()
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
        content.title = String(localized: "Repos terminé")
        content.body = lastNext.isEmpty ? String(localized: "À toi.") : String(localized: "Série suivante : \(lastNext)")
        // Urgente : passe à travers Ne pas déranger et les modes de concentration (pas le mode silence).
        content.interruptionLevel = .timeSensitive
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
    /// Pendant le repos seulement, le son du repos garde l'app éveillée écran verrouillé (`RestSound.hold`) : les bips
    /// sonnent donc à l'heure, même en mode silencieux. Si l'app n'a pas pu le lancer (série cochée depuis la montre,
    /// app endormie), c'est la notification qui sonne, avec les mêmes bips.
    private func scheduleTick() {
        tickTask?.cancel()
        guard let endsAt else { return }
        let beeps = Self.beepsEnabled && endsAt.timeIntervalSinceNow > Self.beepLead + 1
        if beeps { RestSound.hold() }
        tickTask = Task { [weak self] in
            guard let self else { return }
            if beeps {
                await Self.sleep(until: endsAt.addingTimeInterval(-Self.beepLead - 0.5))
                // Encore à l'heure et le son tient : l'app sonne elle-même, la notification passe sans son (pas de bips
                // en double). Sinon (son coupé par un appel, Siri…), la notification garde ses bips.
                guard !Task.isCancelled, self.endsAt == endsAt else { return }
                if !RestSound.isHolding { RestSound.hold() }
                if endsAt.timeIntervalSinceNow > Self.beepLead + 0.2, RestSound.isHolding { self.silenceNotification() }
                await Self.sleep(until: endsAt.addingTimeInterval(-Self.beepLead))
                guard !Task.isCancelled, self.endsAt == endsAt else { return }
                if endsAt.timeIntervalSinceNow > Self.beepLead - 0.5, !RestSound.play() {
                    // Le son n'a pas pu partir : la notification resonne avec les bips.
                    self.restoreNotificationSound()
                }
            }
            await Self.sleep(until: endsAt)
            guard !Task.isCancelled, self.endsAt == endsAt else { return }
            self.endsAt = nil
            // Redessine la Live Activity : il ne reste que « Série faite ».
            if let activity = self.activity {
                Task { await activity.update(ActivityContent(state: activity.content.state, staleDate: nil)) }
            }
            // Le repos est fini : on rend le son (la musique reprend, l'app peut s'endormir jusqu'au prochain repos).
            try? await Task.sleep(for: .seconds(1))
            if self.endsAt == nil { RestSound.release() }
        }
    }

    private static func sleep(until date: Date) async {
        let wait = date.timeIntervalSinceNow
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
    }

    /// Les bips n'ont pas pu être joués par l'app : la notification sonne tout de suite, avec le son par défaut
    /// (le fichier des bips commence 3 s avant la fin, il serait en retard).
    private func restoreNotificationSound() {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Repos terminé")
        content.body = lastNext.isEmpty ? String(localized: "À toi.") : String(localized: "Série suivante : \(lastNext)")
        content.interruptionLevel = .timeSensitive
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, (endsAt ?? .now).timeIntervalSinceNow), repeats: false)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
        center.add(UNNotificationRequest(identifier: Self.notificationID, content: content, trigger: trigger))
    }

    /// La même notification, à la fin du repos et sans son : l'app éveillée joue les bips elle-même.
    private func silenceNotification() {
        guard let endsAt else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Repos terminé")
        content.body = lastNext.isEmpty ? String(localized: "À toi.") : String(localized: "Série suivante : \(lastNext)")
        content.interruptionLevel = .timeSensitive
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
///
/// Pour que les bips partent à l'heure écran verrouillé, l'app doit rester éveillée pendant le repos : la session audio
/// est ouverte du début du repos jusqu'aux bips de la fin (mode audio d'arrière-plan), et rendue juste après. Entre deux
/// repos, rien ne tourne : l'app ne garde pas le son pour rien (règle 2.5.4 d'Apple).
/// « Série faite » et « +15 s » de la Live Activity sont des `AudioPlaybackIntent` : iOS laisse l'app relancer le son
/// du repos depuis l'écran verrouillé. Depuis la montre, si l'app dort, c'est la notification qui sonne.
/// Un appel, Siri ou une alarme coupent le son pendant un repos : il repart tout seul après.
@MainActor
enum RestSound {
    private static var player: AVAudioPlayer?
    private static var keepAlive: AVAudioPlayer?
    private static var observers: [NSObjectProtocol] = []
    /// Une séance est en cours : le son muet doit tourner (relancé après une coupure).
    private static var wanted = false
    private static var url: URL? { Bundle.main.url(forResource: "rest-end", withExtension: "wav") }

    /// Le son muet tourne : l'app est éveillée et peut jouer les bips.
    static var isHolding: Bool { keepAlive?.isPlaying == true }

    @discardableResult
    private static func activate() -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, options: [.mixWithOthers])
            try session.setActive(true)
            return true
        } catch {
            print("Fonte : son indisponible :", error)
            return false
        }
    }

    /// Lance (ou relance) le son muet qui garde l'app éveillée.
    static func hold() {
        guard RestTimer.beepsEnabled, let url else { return }
        wanted = true
        observeInterruptions()
        if let keepAlive {
            if !keepAlive.isPlaying, activate() { keepAlive.play() }
            return
        }
        guard activate() else { return }
        keepAlive = try? AVAudioPlayer(contentsOf: url)
        keepAlive?.volume = 0
        keepAlive?.numberOfLoops = -1
        keepAlive?.play()
    }

    /// Joue les bips. Renvoie faux si le son n'a pas pu partir.
    @discardableResult
    static func play() -> Bool {
        guard let url, activate(), let sound = try? AVAudioPlayer(contentsOf: url) else { return false }
        player = sound
        let started = sound.play()
        // « Écouter » dans les réglages : on rend la main à la musique après les bips.
        if keepAlive == nil {
            Task {
                try? await Task.sleep(for: .seconds(4.2))
                if keepAlive == nil, player?.isPlaying != true { stop() }
            }
        }
        return started
    }

    /// Coupe les bips, mais garde le son du repos ouvert.
    static func stopBeeps() {
        player?.stop()
        player = nil
    }

    /// Fin du repos : on attend la fin des bips, puis on rend le son (l'app peut s'endormir jusqu'au prochain repos).
    static func release() {
        if player?.isPlaying == true {
            Task {
                try? await Task.sleep(for: .seconds(0.5))
                if RestTimer.shared.isRunning { return }
                release()
            }
            return
        }
        stop()
    }

    /// Fin de séance : tout s'arrête, la musique reprend son volume normal.
    static func stop() {
        wanted = false
        guard player != nil || keepAlive != nil else { return }
        player?.stop()
        keepAlive?.stop()
        player = nil
        keepAlive = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Après un appel, Siri ou une alarme, iOS coupe notre son : on le relance, sinon l'app s'endort et se tait.
    private static func observeInterruptions() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard raw.flatMap(AVAudioSession.InterruptionType.init(rawValue:)) == .ended else { return }
            MainActor.assumeIsolated { resume() }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                keepAlive = nil
                player = nil
                resume()
            }
        })
    }

    private static func resume() {
        guard wanted else { return }
        hold()
    }
}
