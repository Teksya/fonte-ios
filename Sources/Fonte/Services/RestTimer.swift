// Le minuteur de repos : compte à rebours dans l'app, notification locale à la fin (même app fermée, sans réseau),
// et Live Activity sur l'écran verrouillé et la Dynamic Island.
import ActivityKit
import Foundation
import Observation
import UserNotifications
import FonteKit

@MainActor
@Observable
final class RestTimer {
    private(set) var endsAt: Date?
    private(set) var total: Int = 0
    private var activity: Activity<RestActivityAttributes>?
    private static let notificationID = "fonte.rest"

    var isRunning: Bool { (endsAt ?? .distantPast) > .now }
    func remaining(at date: Date = .now) -> Int { max(0, Int((endsAt ?? date).timeIntervalSince(date).rounded(.up))) }

    static func requestPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    /// Lance (ou relance) le repos.
    func start(seconds: Int, workout: Workout, next: String, target: String?) {
        guard seconds > 0 else { stop(); return }
        total = seconds
        endsAt = Date.now.addingTimeInterval(TimeInterval(seconds))
        scheduleNotification(next: next)
        let state = RestActivityAttributes.ContentState(endsAt: endsAt!, restSeconds: seconds, nextLabel: next, nextTarget: target)
        Task { await show(state, workout: workout) }
    }

    /// +15 s / −15 s.
    func adjust(by seconds: Int) {
        guard let endsAt, isRunning else { return }
        let newEnd = endsAt.addingTimeInterval(TimeInterval(seconds))
        guard newEnd > .now else { stop(); return }
        self.endsAt = newEnd
        total = max(total + seconds, 1)
        scheduleNotification(next: nil)
        if let activity {
            var state = activity.content.state
            state.endsAt = newEnd
            state.restSeconds = total
            Task { await activity.update(ActivityContent(state: state, staleDate: newEnd)) }
        }
    }

    func stop() {
        endsAt = nil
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
        content.sound = .default
        content.interruptionLevel = .active
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, endsAt.timeIntervalSinceNow), repeats: false)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
        center.add(UNNotificationRequest(identifier: Self.notificationID, content: content, trigger: trigger))
    }

    private func show(_ state: RestActivityAttributes.ContentState, workout: Workout) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let content = ActivityContent(state: state, staleDate: state.endsAt)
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
