// Une lecture de la base qui se met à jour toute seule quand les tables lues changent (ValueObservation de GRDB).
// Remplace le @Query de SwiftData : `@State private var x = LiveQuery([]) { db in … }`.
import Foundation
import GRDB
import Observation

@MainActor
@Observable
final class LiveQuery<Value> {
    private(set) var value: Value
    @ObservationIgnored private var cancellable: AnyDatabaseCancellable?

    init(_ initial: Value, database: AppDatabase = .shared, _ fetch: @escaping @Sendable (Database) throws -> Value) {
        value = initial
        let observation = ValueObservation.tracking(fetch)
        cancellable = observation.start(in: database.writer, scheduling: .immediate) { error in
            print("Fonte : lecture impossible :", error)
        } onChange: { [weak self] value in
            self?.value = value
        }
    }
}
