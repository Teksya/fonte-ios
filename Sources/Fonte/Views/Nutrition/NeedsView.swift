import SwiftUI
import FonteKit

/// « Tes besoins » du site (contentSchema de src/app/pages/Nutrition.ts) : comment Fonte calcule tes objectifs,
/// avec tes chiffres. Tous les nombres viennent de `Nutrition.needs` (FonteKit), rien n'est recalculé ici.
struct NeedsView: View {
    @Environment(\.dismiss) private var dismiss
    /// La dernière pesée, celle qui sert au calcul.
    let weightKg: Double?
    @State private var profile = ProfileStore.load()

    /// Repères moyens pour un adulte modérément actif : AVERAGE_NEEDS de src/nutrition.ts.
    private static let averageNeeds: KeyValuePairs<String, Double> = ["Homme": 2500, "Femme": 2000]

    var body: some View {
        let needs = Nutrition.needs(profile: profile, weightKg: weightKg)
        NavigationStack {
            List {
                if !needs.missing.isEmpty {
                    Section {
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Il manque des informations").font(.headline)
                                Text("Ajoute \(needs.missing.joined(separator: ", ")). En attendant, les repères moyens sont plus bas.")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "info.circle.fill").foregroundStyle(.orange)
                        }
                        .padding(.vertical, 4)
                    }
                }
                Section {
                    if let kcal = needs.kcal {
                        ForEach(lines(needs, kcal: kcal), id: \.self) { line in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("•").foregroundStyle(.fonte)
                                Text(line).font(.subheadline)
                            }
                            .padding(.vertical, 2)
                        }
                    } else {
                        Text("Complète ton profil pour voir le détail du calcul.").foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Tes besoins")
                } footer: {
                    Text("Des estimations, pas des mesures ni un avis médical : suis ton poids sur deux ou trois semaines et ajuste de 100 à 200 kcal si besoin.")
                }
                Section {
                    NavigationLink {
                        ProfileForm(profile: $profile)
                    } label: {
                        Label("Mon profil et mon activité", systemImage: "slider.horizontal.3")
                    }
                } footer: {
                    Text("Ton poids vient de ta dernière pesée. Tu peux aussi fixer toi-même tes calories et tes protéines dans ton profil.")
                }
                Section {
                    ForEach(Array(Self.averageNeeds.enumerated()), id: \.offset) { _, average in
                        LabeledContent(average.key, value: "environ \(Format.number(average.value, maxDecimals: 0)) kcal par jour")
                    }
                    Text("Plus grand, plus lourd, plus jeune ou plus actif : plus de besoins. L'inverse : moins.")
                        .font(.footnote).foregroundStyle(.secondary)
                    NavigationLink { NutritionGuideView() } label: { Label("Lire le guide nutrition", systemImage: "book") }
                } header: {
                    Text("Repères moyens")
                } footer: {
                    Text("Pour un adulte modérément actif. Utile pour se situer, pas pour remplacer ton calcul.")
                }
            }
            .navigationTitle("Tes besoins")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: profile) { _, new in ProfileStore.save(new) }
            .toolbar { Button("OK") { dismiss() } }
        }
    }

    /// Le calcul pas à pas, avec les chiffres de `Needs`.
    private func lines(_ needs: Needs, kcal: Double) -> [String] {
        let n = { (x: Double) in Format.number(x, maxDecimals: 0) }
        var out: [String] = []
        if let bmr = needs.bmr, let maintenance = needs.maintenance {
            out.append("Au repos, ton corps dépense environ \(n(bmr)) kcal par jour (formule de Mifflin-St Jeor : poids, taille, âge, sexe).")
            let days = profile.trainingDaysPerWeek
            let sessions = days == 0 ? "sans séance dans la semaine" : "tes \(days) séance\(days > 1 ? "s" : "") par semaine"
            out.append("Avec ton activité (\(profile.activity.label.lowercased())) et \(sessions) (× \(Format.number(needs.factor))), tu dépenses environ \(n(maintenance)) kcal : c'est ton maintien.")
        }
        if needs.kcalCustom {
            out.append("Tu as choisi \(n(kcal)) kcal par jour.")
        } else {
            let adjustment = profile.goal?.energyAdjustment ?? 0
            let goal = profile.goal.map { "Objectif « \($0.label) » : " } ?? ""
            let percent = n(abs(adjustment) * 100)
            let change = adjustment > 0 ? "+\(percent) % pour construire du muscle sans trop de gras"
                : adjustment < 0 ? "−\(percent) % pour perdre du gras en gardant ton muscle"
                : "on reste au maintien"
            out.append("\(goal)\(change), soit \(n(kcal)) kcal.")
            // Le calcul ne descend jamais sous le métabolisme de base (Nutrition.needs) : on le dit quand c'est le cas.
            if adjustment < 0, let bmr = needs.bmr, let maintenance = needs.maintenance, kcal > maintenance * (1 + adjustment) + 5, kcal <= bmr + 5 {
                out.append("Jamais sous ton métabolisme de base : un déficit plus fort coûterait du muscle.")
            }
        }
        let proteinWhy: String
        if profile.proteinCustom != nil {
            proteinWhy = "choisies dans ton profil"
        } else if let weightKg {
            proteinWhy = "\(Format.number((profile.goal ?? .forme).proteinPerKg, maxDecimals: 1)) g par kg pour \(Format.number(weightKg, maxDecimals: 1)) kg"
        } else {
            proteinWhy = "repère sans pesée"
        }
        var macros = "Protéines \(n(needs.protein)) g (\(proteinWhy))"
        if let fat = needs.fat, let carbs = needs.carbs {
            macros += ", lipides \(n(fat)) g (un quart des calories, jamais moins de 0,6 g par kg), glucides \(n(carbs)) g (le reste, ton carburant pour les séances)."
        } else {
            macros += "."
        }
        out.append(macros)
        if let water = needs.waterL {
            out.append("Eau : environ \(Format.number(water, maxDecimals: 1)) L par jour (35 ml par kg), plus un demi-litre à un litre par heure de séance.")
        }
        return out
    }
}
