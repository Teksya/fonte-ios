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
        /// La série que « Série faite » coche, depuis l'écran verrouillé.
        public var nextSetId: Int64?

        public init(endsAt: Date, restSeconds: Int, nextLabel: String, nextTarget: String?, nextSetId: Int64? = nil) {
            self.endsAt = endsAt; self.restSeconds = restSeconds; self.nextLabel = nextLabel; self.nextTarget = nextTarget
            self.nextSetId = nextSetId
        }
    }

    public var workoutName: String
    public var startedAt: Date

    public init(workoutName: String, startedAt: Date) {
        self.workoutName = workoutName; self.startedAt = startedAt
    }
}
#endif
