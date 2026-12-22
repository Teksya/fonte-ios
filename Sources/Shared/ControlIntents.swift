// Les boutons du Centre de contrôle (aussi écran verrouillé et bouton Action). Ce fichier est compilé dans l'app et dans
// l'extension de widgets : iOS exécute l'action dans l'app, qui la branche à son lancement (voir RestActions.swift).
// Seulement dans le build Xcode (drapeau APP_INTENTS), comme les autres App Intents.
#if APP_INTENTS
import AppIntents

@MainActor
enum ControlIntentHandler {
    static var startWorkout: (@MainActor () -> Void)?
    static var addWater: (@MainActor (Int) async throws -> Void)?
}

/// Ouvre l'app et démarre la prochaine séance de la rotation, ou rouvre celle en cours.
struct StartWorkoutControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Démarrer la séance"
    static let isDiscoverable = false
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        ControlIntentHandler.startWorkout?()
        return .result()
    }
}

/// Note un verre d'eau sans ouvrir l'app. `LiveActivityIntent` fait exécuter l'action par l'app, qui seule écrit dans la base.
struct AddWaterControlIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Ajouter 25 cl d'eau"
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        try await ControlIntentHandler.addWater?(250)
        return .result()
    }
}
#endif
