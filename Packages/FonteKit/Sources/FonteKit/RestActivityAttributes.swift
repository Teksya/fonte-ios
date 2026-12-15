// La Live Activity du repos : partagée entre l'app (qui la lance) et l'extension de widgets (qui la dessine).
#if canImport(ActivityKit)
import ActivityKit
import Foundation

public struct RestActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        /// Fin du repos. Le compte à rebours est dessiné par le système, sans réveiller l'app.
        public var endsAt: Date
        public var restSeconds: Int
        /// « Développé couché · série 3/4 ».
        public var nextLabel: String
        /// « 82,5 × 6 », la série à faire après le repos.
        public var nextTarget: String?

        public init(endsAt: Date, restSeconds: Int, nextLabel: String, nextTarget: String?) {
            self.endsAt = endsAt; self.restSeconds = restSeconds; self.nextLabel = nextLabel; self.nextTarget = nextTarget
        }
    }

    public var workoutName: String
    public var startedAt: Date

    public init(workoutName: String, startedAt: Date) {
        self.workoutName = workoutName; self.startedAt = startedAt
    }
}
#endif
