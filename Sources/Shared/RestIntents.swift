// Les boutons de la Live Activity du repos. Ce fichier est compilé dans l'app et dans l'extension de widgets
// (project.yml) : iOS exécute l'action dans l'app, même fermée, sans la mettre au premier plan ni déverrouiller.
// Seulement dans le build Xcode (drapeau APP_INTENTS) : xtool n'enregistre pas encore les App Intents.
#if APP_INTENTS
import AppIntents
import FonteKit

/// Ce que fait l'app quand on touche un bouton (branché au lancement de l'app, voir RestActions.swift).
@MainActor
enum RestIntentHandler {
    static var handle: (@MainActor (RestAction) async -> Void)?

    static func run(_ action: RestAction) async {
        await handle?(action)
    }
}

// « +15 s » et « Série faite » relancent le repos, donc son son : `AudioPlaybackIntent` permet à l'app de l'ouvrir
// depuis l'écran verrouillé.
struct RestAddTimeIntent: LiveActivityIntent, AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Ajouter 15 s au repos"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await RestIntentHandler.run(.addTime)
        return .result()
    }
}

struct RestSkipIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Passer le repos"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await RestIntentHandler.run(.skip)
        return .result()
    }
}

struct RestSetDoneIntent: LiveActivityIntent, AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Série faite"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await RestIntentHandler.run(.setDone)
        return .result()
    }
}
#endif
