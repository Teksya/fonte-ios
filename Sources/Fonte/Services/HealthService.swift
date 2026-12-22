// Apple Santé : la fréquence cardiaque de la montre (en direct pendant la séance, puis par série), les pas,
// les calories actives, le poids dans les deux sens, et chaque séance enregistrée comme « Musculation ».
import Foundation
import HealthKit
import Observation
import GRDB
import FonteKit

@MainActor
@Observable
final class HealthService {
    struct Today: Equatable {
        var steps: Double?
        var activeKcal: Double?
        var restingHeartRate: Double?
    }

    private let store = HKHealthStore()
    private(set) var isAuthorized = UserDefaults.standard.bool(forKey: "healthAuthorized")
    private(set) var today = Today()
    /// Pourquoi la connexion à Santé a échoué (affiché dans Plus › Réglages › Apple Santé), au lieu d'échouer en silence.
    private(set) var lastError: String?
    /// Dernière fréquence cardiaque reçue pendant la séance (la montre l'envoie à Santé).
    private(set) var liveHeartRate: Double?
    @ObservationIgnored private var liveTask: Task<Void, Never>?

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private static let heartRate = HKQuantityType(.heartRate)
    private static let restingHeartRate = HKQuantityType(.restingHeartRate)
    private static let steps = HKQuantityType(.stepCount)
    private static let activeEnergy = HKQuantityType(.activeEnergyBurned)
    private static let bodyMass = HKQuantityType(.bodyMass)
    private static let bpm = HKUnit.count().unitDivided(by: .minute())

    func requestAuthorization() async {
        guard isAvailable else {
            lastError = String(localized: "Apple Santé n'est pas disponible sur cet appareil.")
            return
        }
        lastError = nil
        let read: Set<HKObjectType> = [Self.heartRate, Self.restingHeartRate, Self.steps, Self.activeEnergy, Self.bodyMass, HKObjectType.workoutType()]
        let share: Set<HKSampleType> = [HKObjectType.workoutType(), Self.activeEnergy, Self.bodyMass]
        do {
            try await store.requestAuthorization(toShare: share, read: read)
            isAuthorized = true
            UserDefaults.standard.set(true, forKey: "healthAuthorized")
            await refreshToday()
            await importWeights()
        } catch {
            print("Fonte : Santé refusé :", error)
            lastError = error.localizedDescription
        }
    }

    // MARK: Aujourd'hui

    func refreshToday() async {
        guard isAuthorized else { return }
        let start = Calendar.current.startOfDay(for: .now)
        var result = Today()
        result.steps = await sum(Self.steps, unit: .count(), from: start, to: .now)
        result.activeKcal = await sum(Self.activeEnergy, unit: .kilocalorie(), from: start, to: .now)
        result.restingHeartRate = await latest(Self.restingHeartRate, unit: Self.bpm)?.value
        today = result
    }

    private func sum(_ type: HKQuantityType, unit: HKUnit, from start: Date, to end: Date) async -> Double? {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let descriptor = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: type, predicate: predicate), options: .cumulativeSum)
        return try? await descriptor.result(for: store)?.sumQuantity()?.doubleValue(for: unit)
    }

    private func latest(_ type: HKQuantityType, unit: HKUnit) async -> (value: Double, date: Date, uuid: UUID)? {
        let descriptor = HKSampleQueryDescriptor(predicates: [.quantitySample(type: type)], sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        guard let sample = try? await descriptor.result(for: store).first else { return nil }
        return (sample.quantity.doubleValue(for: unit), sample.endDate, sample.uuid)
    }

    private func samples(_ type: HKQuantityType, from start: Date, to end: Date) async -> [HKQuantitySample] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let descriptor = HKSampleQueryDescriptor(predicates: [.quantitySample(type: type, predicate: predicate)], sortDescriptors: [SortDescriptor(\.startDate)])
        return (try? await descriptor.result(for: store)) ?? []
    }

    // MARK: Pendant la séance

    /// Suit la fréquence cardiaque que la montre envoie à Santé. Elle en envoie une toutes les quelques minutes,
    /// et en continu quand une séance « Musculation » tourne sur la montre.
    func startLiveHeartRate(since start: Date) {
        guard isAuthorized, liveTask == nil else { return }
        let predicate = HKQuery.predicateForSamples(withStart: start.addingTimeInterval(-60), end: nil)
        let descriptor = HKAnchoredObjectQueryDescriptor(predicates: [.quantitySample(type: Self.heartRate, predicate: predicate)], anchor: nil)
        let results = descriptor.results(for: store)
        liveTask = Task { [weak self] in
            do {
                for try await update in results {
                    guard let last = update.addedSamples.max(by: { $0.endDate < $1.endDate }) else { continue }
                    self?.liveHeartRate = last.quantity.doubleValue(for: Self.bpm)
                }
            } catch {}
        }
    }

    func stopLiveHeartRate() {
        liveTask?.cancel()
        liveTask = nil
        liveHeartRate = nil
    }

    // MARK: Fin de séance

    /// Relit la fréquence cardiaque de la séance (par série et en tout), puis l'enregistre dans Santé
    /// (sauf si la montre a déjà enregistré une séance au même moment : pas de doublon dans les anneaux).
    func record(workout: Workout, sets: [(id: Int64, doneAt: Date)], volume: Double) async {
        guard isAuthorized, let workoutId = workout.id, let end = workout.endedAt else { return }
        let start = workout.startedAt

        let heart = await samples(Self.heartRate, from: start, to: end)
        let values = heart.map { $0.quantity.doubleValue(for: Self.bpm) }
        var perSet: [Int64: Double] = [:]
        for set in sets {
            // La mesure la plus proche de la fin de la série, à 3 minutes près.
            let nearest = heart.min { abs($0.endDate.timeIntervalSince(set.doneAt)) < abs($1.endDate.timeIntervalSince(set.doneAt)) }
            if let nearest, abs(nearest.endDate.timeIntervalSince(set.doneAt)) < 180 {
                perSet[set.id] = nearest.quantity.doubleValue(for: Self.bpm).rounded()
            }
        }
        let average = values.isEmpty ? nil : (values.reduce(0, +) / Double(values.count)).rounded()
        let maximum = values.max()

        var kcal = await sum(Self.activeEnergy, unit: .kilocalorie(), from: start, to: end)
        var watchRecorded = await hasOtherWorkout(from: start, to: end)
        // La montre a suivi la séance : sa séance d'entraînement arrive dans Santé quelques secondes après la fin.
        if !watchRecorded, let watchStart = WatchBridge.shared.lastWatchSessionStart, watchStart >= start.addingTimeInterval(-300) {
            for _ in 0..<10 where !watchRecorded {
                try? await Task.sleep(for: .seconds(2))
                watchRecorded = await hasOtherWorkout(from: start, to: end)
            }
        }
        if !watchRecorded {
            // Pas de séance sur la montre : on estime (MET 5, musculation soutenue) si Santé n'a rien mesuré.
            if kcal == nil || kcal == 0 {
                let weight = (try? await AppDatabase.shared.writer.read { db in try Queries.latestWeight(db) }) ?? nil
                kcal = (5 * (weight ?? 75) * end.timeIntervalSince(start) / 3600).rounded()
            }
            await saveWorkout(workout, kcal: kcal ?? 0, volume: volume)
        }
        try? WorkoutService().saveHealth(workoutId: workoutId, perSet: perSet, average: average, max: maximum, kcal: kcal.map { $0.rounded() })
        await refreshToday()
    }

    private func hasOtherWorkout(from start: Date, to end: Date) async -> Bool {
        let predicate = HKQuery.predicateForSamples(withStart: start.addingTimeInterval(-600), end: end.addingTimeInterval(600))
        let descriptor = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [])
        let workouts = (try? await descriptor.result(for: store)) ?? []
        return workouts.contains { $0.sourceRevision.source.bundleIdentifier != Bundle.main.bundleIdentifier }
    }

    private func saveWorkout(_ workout: Workout, kcal: Double, volume: Double) async {
        guard let end = workout.endedAt else { return }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        do {
            try await builder.beginCollection(at: workout.startedAt)
            if kcal > 0 {
                let energy = HKQuantitySample(type: Self.activeEnergy, quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal),
                                              start: workout.startedAt, end: end)
                try await builder.addSamples([energy])
            }
            try await builder.addMetadata([
                HKMetadataKeyExternalUUID: workout.uuid.uuidString,
                HKMetadataKeyWorkoutBrandName: "Fonte",
                "FonteVolumeKg": volume.rounded(),
            ])
            try await builder.endCollection(at: end)
            _ = try await builder.finishWorkout()
        } catch {
            print("Fonte : séance non enregistrée dans Santé :", error)
        }
    }

    // MARK: Poids

    /// Importe les pesées de Santé (balance connectée…) des 180 derniers jours.
    func importWeights() async {
        guard isAuthorized else { return }
        let weights = await samples(Self.bodyMass, from: .now.addingTimeInterval(-180 * 86_400), to: .now)
        guard !weights.isEmpty else { return }
        try? await AppDatabase.shared.writer.write { db in
            for sample in weights where sample.sourceRevision.source.bundleIdentifier != Bundle.main.bundleIdentifier {
                let uuid = sample.uuid.uuidString
                if try BodyMetric.filter(sql: "healthUUID = ?", arguments: [uuid]).fetchCount(db) > 0 { continue }
                var metric = BodyMetric(date: sample.endDate, weightKg: (sample.quantity.doubleValue(for: .gramUnit(with: .kilo)) * 10).rounded() / 10)
                metric.healthUUID = uuid
                try metric.insert(db)
            }
        }
    }

    /// Une pesée notée dans Fonte part aussi dans Santé.
    func saveWeight(_ kg: Double, at date: Date) async {
        guard isAuthorized else { return }
        let sample = HKQuantitySample(type: Self.bodyMass, quantity: HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: kg), start: date, end: date)
        try? await store.save(sample)
    }
}
