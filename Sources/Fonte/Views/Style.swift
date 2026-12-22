import SwiftUI

extension ShapeStyle where Self == Color {
    /// Le bleu de Fonte, celui du site (#2563eb), plus clair en mode sombre pour rester lisible sur les cartes.
    static var fonte: Color { FonteColor.accent }
    /// Le même bleu en fond, sous du texte blanc : identique en clair et en sombre.
    static var fonteFill: Color { FonteColor.fill }
}

private enum FonteColor {
    static let fill = Color(red: 37 / 255, green: 99 / 255, blue: 235 / 255)
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 77 / 255, green: 134 / 255, blue: 247 / 255, alpha: 1)
            : UIColor(red: 37 / 255, green: 99 / 255, blue: 235 / 255, alpha: 1)
    })
}

// Liquid Glass n'existe qu'avec le SDK iOS 26 ou plus. On ne sait pas toujours avec quel SDK xtool compile :
// FoundationModels n'existe lui aussi qu'à partir de ce SDK, il sert donc de test à la compilation.
// Sans lui, ou avant iOS 26 sur le téléphone, on retombe sur les matériaux et les boutons d'avant.

extension View {
    /// Un fond en verre (iOS 26), ou un matériau flouté avant.
    @ViewBuilder
    func glassBackground(in shape: some Shape, tint: Color? = nil, interactive: Bool = false) -> some View {
        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
        #else
        background(.regularMaterial, in: shape)
        #endif
    }

    /// Un bouton en verre (iOS 26), ou un bouton bordé avant. `prominent` : l'action principale, remplie de la teinte.
    @ViewBuilder
    func glassButton(prominent: Bool = false) -> some View {
        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        } else {
            legacyButton(prominent: prominent)
        }
        #else
        legacyButton(prominent: prominent)
        #endif
    }

    @ViewBuilder
    private func legacyButton(prominent: Bool) -> some View {
        if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
    }

    /// Le repos en cours au-dessus de la barre d'onglets (iOS 26.1), visible depuis tous les onglets.
    @ViewBuilder
    func restAccessory(isEnabled: Bool) -> some View {
        #if canImport(FoundationModels)
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: isEnabled) { RestAccessory() }
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// La barre d'onglets se réduit quand on fait défiler vers le bas (iOS 26).
    @ViewBuilder
    func minimizingTabBar() -> some View {
        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// Une carte de contenu posée sur le fond groupé, sans le fond blanc de la ligne de liste.
    func cardRow() -> some View {
        listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
    }

    /// Le fond d'une carte de contenu (le verre est réservé aux contrôles qui flottent).
    func cardBackground(cornerRadius: CGFloat = 22) -> some View {
        background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// Un chiffre et sa légende, avec une icône : les tuiles de Progrès et l'en-tête de séance.
struct StatTile: View {
    let value: String
    let label: LocalizedStringKey
    var symbol: String?
    var tint: Color = .fonte
    /// Une ligne de plus sous le libellé (comparaison, ce qui reste).
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let symbol {
                Image(systemName: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(tint)
            }
            Text(value).font(.title2.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            if let detail {
                Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .cardBackground(cornerRadius: 20)
    }
}
