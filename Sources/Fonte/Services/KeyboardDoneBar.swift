// Le pavé numérique d'iOS n'a pas de touche Retour : une fois la charge ou les répétitions tapées, rien ne le fermait.
// On pose une barre « OK » au-dessus de chaque clavier de l'app (champs de chiffres et notes sur plusieurs lignes),
// partout d'un coup, feuilles comprises, sans toucher à chaque écran.
import UIKit

@MainActor
enum KeyboardDoneBar {
    static func install() {
        let center = NotificationCenter.default
        center.addObserver(forName: UITextField.textDidBeginEditingNotification, object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                // La recherche a sa propre touche et se ferme en faisant défiler.
                guard let field = note.object as? UITextField, !(field is UISearchTextField), field.inputAccessoryView == nil else { return }
                field.inputAccessoryView = makeBar()
                field.reloadInputViews()
            }
        }
        center.addObserver(forName: UITextView.textDidBeginEditingNotification, object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                guard let view = note.object as? UITextView, view.isEditable, view.inputAccessoryView == nil else { return }
                view.inputAccessoryView = makeBar()
                view.reloadInputViews()
            }
        }
    }

    /// « OK » à droite : l'action part au champ actif (chaîne des répondeurs), qui rend le clavier.
    private static func makeBar() -> UIToolbar {
        let bar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        let done = UIBarButtonItem(title: "OK", style: .done, target: nil, action: #selector(UIResponder.resignFirstResponder))
        bar.items = [UIBarButtonItem(systemItem: .flexibleSpace), done]
        bar.sizeToFit()
        return bar
    }
}
