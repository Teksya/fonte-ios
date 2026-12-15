// Siri, l'app Raccourcis et le bouton Action : démarrer la séance, ajouter de l'eau ou des protéines, noter son poids.
// Seulement dans le build Xcode (drapeau APP_INTENTS) : xtool n'enregistre pas encore les App Intents.
#if APP_INTENTS
import AppIntents
import Foundation
import FonteKit

struct StartWorkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Démarrer la séance"
    static let description = IntentDescription("Démarre la prochaine séance de ta rotation, ou rouvre celle en cours.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppActions.startNextWorkout()
        return .result()
    }
}

struct AddWaterIntent: AppIntent {
    static let title: LocalizedStringResource = "Ajouter de l'eau"
    static let description = IntentDescription("Ajoute de l'eau au journal du jour.")

    @Parameter(title: "Quantité (ml)", default: 250)
    var milliliters: Int

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let day = Day.key()
        try NutritionService().addWater(milliliters, day: day)
        await WidgetService.refresh()
        let total = (try? await AppDatabase.shared.writer.read { db in try NutritionDay.load(day, db).waterMl }) ?? milliliters
        let text = "C'est noté : \(milliliters) ml. Tu en es à \(Format.number(Double(total) / 1000, maxDecimals: 1)) L aujourd'hui."
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

struct AddProteinIntent: AppIntent {
    static let title: LocalizedStringResource = "Ajouter des protéines"
    static let description = IntentDescription("Ajoute des protéines au journal du jour (shaker, barre…).")

    @Parameter(title: "Protéines (g)", default: 20)
    var grams: Int

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let day = Day.key()
        try NutritionService().logManual(label: "Protéines (raccourci)", macros: Macros(protein: Double(grams)), meal: Meal.at(.now), day: day)
        await WidgetService.refresh()
        let snapshot = WidgetSnapshot.load()
        var text = "C'est noté : \(grams) g de protéines."
        if let snapshot, snapshot.day == day {
            let left = max(0, snapshot.proteinTarget - snapshot.protein)
            text += left > 0 ? " Il t'en reste \(Int(left)) g aujourd'hui." : " Objectif du jour atteint."
        }
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

struct LogWeightIntent: AppIntent {
    static let title: LocalizedStringResource = "Noter mon poids"
    static let description = IntentDescription("Ajoute une pesée.")

    @Parameter(title: "Poids (kg)", requestValueDialog: IntentDialog("Combien pèses-tu ?"))
    var weight: Double

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard weight > 20, weight < 400 else {
            return .result(dialog: IntentDialog(stringLiteral: "Ce poids ne semble pas juste, je ne l'ai pas noté."))
        }
        try await AppDatabase.shared.writer.write { db in
            var metric = BodyMetric(date: .now, weightKg: weight)
            try metric.insert(db)
        }
        return .result(dialog: IntentDialog(stringLiteral: "C'est noté : \(Format.kg(weight))."))
    }
}

struct FonteShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartWorkoutIntent(),
                    phrases: ["Démarre ma séance \(.applicationName)", "Lance ma séance avec \(.applicationName)", "Séance \(.applicationName)"],
                    shortTitle: "Démarrer la séance", systemImageName: "figure.strengthtraining.traditional")
        AppShortcut(intent: AddWaterIntent(),
                    phrases: ["Ajoute de l'eau dans \(.applicationName)", "J'ai bu de l'eau \(.applicationName)"],
                    shortTitle: "Ajouter de l'eau", systemImageName: "drop.fill")
        AppShortcut(intent: AddProteinIntent(),
                    phrases: ["Ajoute des protéines dans \(.applicationName)", "J'ai pris un shaker \(.applicationName)"],
                    shortTitle: "Ajouter des protéines", systemImageName: "fork.knife")
        AppShortcut(intent: LogWeightIntent(),
                    phrases: ["Note mon poids dans \(.applicationName)", "Pesée \(.applicationName)"],
                    shortTitle: "Noter mon poids", systemImageName: "scalemass")
    }
}
#endif
