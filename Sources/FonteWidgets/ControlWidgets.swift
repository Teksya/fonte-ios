// Les boutons à ajouter au Centre de contrôle, à l'écran verrouillé ou au bouton Action (iOS 18).
#if APP_INTENTS
import AppIntents
import SwiftUI
import WidgetKit

struct StartWorkoutControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "fr.fonte.app.control.workout") {
            ControlWidgetButton(action: StartWorkoutControlIntent()) {
                Label("Démarrer la séance", systemImage: "figure.strengthtraining.traditional")
            }
        }
        .displayName("Démarrer la séance")
        .description("Ouvre Fonte sur la prochaine séance de ta rotation.")
    }
}

struct AddWaterControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "fr.fonte.app.control.water") {
            ControlWidgetButton(action: AddWaterControlIntent()) {
                Label("Ajouter 25 cl d'eau", systemImage: "drop.fill")
            }
        }
        .displayName("Ajouter 25 cl d'eau")
        .description("Note un verre d'eau dans ton journal, sans ouvrir l'app.")
    }
}
#endif
