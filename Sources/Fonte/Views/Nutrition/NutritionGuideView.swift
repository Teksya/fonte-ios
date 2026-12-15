import SwiftUI

/// Le guide nutrition du site (src/app/pages/NutritionGuide.ts) : les bases d'abord, puis « Pour aller plus loin ».
/// Des repères généraux, pas un avis médical : la dernière partie dit quand voir un professionnel.
struct NutritionGuideView: View {
    private struct Part: Identifiable {
        let title: String
        let symbol: String
        let summary: String
        let items: [String]
        var id: String { title }
    }

    @State private var open: Set<String> = ["Les protéines"]

    var body: some View {
        List {
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Pas besoin d'être parfait").font(.headline)
                        Text("Bien manger la plupart du temps suffit. Commence par les protéines et la régularité des repas ; compter les calories est utile, pas obligatoire.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "lightbulb.fill").foregroundStyle(.fonte)
                }
                .padding(.vertical, 4)
            }
            Section("Les bases") {
                ForEach(Self.basics) { part in row(part) }
            }
            Section {
                ForEach(Self.further) { part in row(part) }
            } header: {
                Text("Pour aller plus loin")
            } footer: {
                Text("Quand les bases sont en place depuis quelques mois : des réglages plus fins, qui comptent surtout après la première ou la deuxième année.")
            }
            Section {
                ForEach(Self.professional, id: \.self) { Text($0).font(.subheadline) }
            } header: {
                Text("Quand demander l'avis d'un professionnel")
            } footer: {
                Text("Ce guide donne des repères généraux, pas un avis médical.")
            }
        }
        .navigationTitle("Guide nutrition")
    }

    private func row(_ part: Part) -> some View {
        DisclosureGroup(isExpanded: Binding(
            get: { open.contains(part.id) },
            set: { if $0 { open.insert(part.id) } else { open.remove(part.id) } }
        )) {
            ForEach(part.items, id: \.self) { item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("•").foregroundStyle(.fonte)
                    Text(item).font(.subheadline)
                }
                .padding(.vertical, 2)
            }
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(part.title).font(.headline)
                    Text(part.summary).font(.caption).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: part.symbol).foregroundStyle(.fonte)
            }
        }
    }

    private static let basics: [Part] = [
        Part(title: "Les calories", symbol: "flame", summary: "L'énergie que tu manges, face à celle que tu dépenses.", items: [
            "Tu manges plus que tu ne dépenses : tu prends du poids. Moins : tu en perds. Autant : il reste stable.",
            "Pour prendre du muscle : un léger surplus, environ 200 à 300 kcal par jour. Vise +0,25 à 0,5 % de ton poids par semaine.",
            "Pour perdre du gras : un déficit modéré, environ 300 à 500 kcal par jour. Vise −0,5 à 1 % de ton poids par semaine, pas plus, pour garder ton muscle.",
            "Le poids varie d'un jour à l'autre (eau, sel, digestion) : pèse-toi le matin, plusieurs fois par semaine, et regarde la moyenne sur deux semaines.",
        ]),
        Part(title: "Les protéines", symbol: "fish", summary: "Ce qui construit et répare le muscle : la priorité.", items: [
            "Vise 1,6 à 2,2 g par kg de poids par jour. Pour 75 kg : 120 à 165 g.",
            "Répartis-les sur 3 ou 4 repas, environ 25 à 40 g à chaque fois.",
            "Sources animales : poulet, dinde, bœuf, poisson, œufs, fromage blanc, skyr, yaourt grec.",
            "Sources végétales : lentilles, pois chiches, haricots, tofu, tempeh, seitan, soja. En végétal, varie les sources au fil de la journée.",
        ]),
        Part(title: "Les glucides", symbol: "bolt", summary: "Le carburant de tes séances, à ne pas fuir.", items: [
            "Ils remplissent tes réserves d'énergie dans les muscles : sans eux, les séances sont plus dures.",
            "Préfère les féculents complets ou peu transformés : riz, pâtes, pommes de terre, flocons d'avoine, pain complet, quinoa, légumineuses.",
            "Fruits et légumes à chaque repas : fibres, vitamines, satiété. Vise environ 30 g de fibres par jour.",
            "Les sucreries et boissons sucrées : en petite quantité, elles ne posent pas de problème ; en grande quantité, elles prennent la place du reste.",
        ]),
        Part(title: "Les lipides", symbol: "sparkles", summary: "Indispensables : hormones, cerveau, vitamines.", items: [
            "Ne descends pas sous 0,6 g par kg et par jour, même en perte de gras.",
            "Privilégie huile d'olive ou de colza, oléagineux (noix, amandes), avocat, poissons gras (sardine, maquereau, saumon) une à deux fois par semaine.",
            "Ils sont très caloriques (9 kcal par gramme, contre 4 pour les protéines et les glucides) : une cuillère d'huile, c'est environ 90 kcal.",
        ]),
        Part(title: "L'eau", symbol: "drop", summary: "Souvent oubliée, elle joue sur la force et la récupération.", items: [
            "Environ 30 à 35 ml par kg et par jour, plus un demi-litre à un litre par heure de séance.",
            "Un repère simple : des urines claires.",
            "Le café compte aussi, l'alcool non : il gêne la récupération et le sommeil.",
        ]),
        Part(title: "Autour de la séance", symbol: "clock", summary: "Le moment compte moins que le total de la journée, mais il aide.", items: [
            "Avant : un vrai repas 2 à 3 heures avant, ou une collation légère 1 heure avant (banane, yaourt, pain et miel).",
            "Après : un repas avec des protéines et des glucides dans les heures qui suivent. Pas besoin de se presser dans les 30 minutes.",
            "Séance le matin à jeun : possible si tu te sens bien, mais mange bien ensuite.",
        ]),
        Part(title: "Sans balance : la méthode de la main", symbol: "hand.raised", summary: "Pour composer une assiette sans peser. Pour une femme, une portion de chaque ; pour un homme, deux.", items: [
            "Protéines : la paume de ta main (viande, poisson, œufs, tofu).",
            "Légumes : ton poing.",
            "Féculents : ta main en coupe.",
            "Matières grasses : ton pouce (huile, beurre, fromage, oléagineux).",
            "Ajuste ensuite selon l'évolution de ton poids.",
        ]),
        Part(title: "Les compléments", symbol: "bag", summary: "Pratiques parfois, jamais indispensables.", items: [
            "Whey ou protéine végétale en poudre : un aliment pratique pour atteindre tes protéines, rien de plus.",
            "Créatine monohydrate : le complément le mieux étudié pour la force, 3 à 5 g par jour, tous les jours, à n'importe quelle heure. À éviter en cas de maladie des reins, sauf avis médical.",
            "Vitamine D : souvent basse en hiver en France, mais à prendre après un dosage et l'avis d'un médecin.",
            "Brûleurs de graisse, boosters, « détox » : inutiles au mieux, risqués au pire.",
        ]),
        Part(title: "Les erreurs fréquentes", symbol: "exclamationmark.triangle", summary: "Ce qui freine le plus, à tous les niveaux.", items: [
            "Pas assez de protéines.",
            "Supprimer tous les glucides ou toutes les graisses.",
            "Un déficit trop fort : fatigue, perte de muscle, abandon.",
            "Changer de plan chaque semaine au lieu d'attendre deux à trois semaines de résultats.",
            "Oublier les boissons (sodas, jus, alcool) dans le calcul.",
            "Manger très bien la semaine et sans limite le week-end : sur 7 jours, ça s'annule vite.",
        ]),
    ]

    private static let further: [Part] = [
        Part(title: "Prise de masse propre", symbol: "chart.line.uptrend.xyaxis", summary: "Plus tu es avancé, plus le muscle se construit lentement : le surplus doit suivre.", items: [
            "Après deux ou trois ans de pratique, un surplus de 100 à 200 kcal (environ +5 %) suffit souvent ; au-delà, c'est surtout du gras.",
            "Vise +0,25 % de ton poids par semaine au plus, et suis aussi ton tour de taille : s'il monte vite, réduis le surplus.",
            "Ajuste toutes les deux à trois semaines, par paliers de 100 à 150 kcal, en regardant la moyenne de ton poids.",
        ]),
        Part(title: "Sèche", symbol: "chart.line.downtrend.xyaxis", summary: "Perdre du gras sans perdre ce que tu as construit.", items: [
            "Déficit qui fait perdre 0,5 à 1 % de ton poids par semaine : plus lent quand tu es déjà sec.",
            "Protéines dans le haut de la fourchette (2 à 2,4 g par kg), et garde tes charges : c'est le signal qui protège le muscle.",
            "Ta dépense hors salle baisse quand tu manges moins (tu bouges moins sans t'en rendre compte) : garde un nombre de pas stable.",
            "Sur une longue sèche, une à deux semaines au maintien toutes les 6 à 12 semaines aident à tenir.",
        ]),
        Part(title: "Recomposition", symbol: "arrow.left.arrow.right", summary: "Perdre du gras et prendre du muscle en même temps.", items: [
            "Elle marche surtout en reprise après une pause, en début de pratique, ou avec du gras à perdre.",
            "Recette : calories au maintien ou un peu en dessous, protéines hautes, entraînement progressif.",
            "La balance bouge peu : juge sur les charges, le tour de taille et les photos.",
        ]),
        Part(title: "Répartition et timing", symbol: "clock.arrow.2.circlepath", summary: "Des gains modestes, utiles quand le reste est réglé.", items: [
            "Environ 0,3 à 0,4 g de protéines par kg à chaque repas, sur 4 repas, couvre bien la journée.",
            "Une portion de protéines lentes avant de dormir (fromage blanc, skyr, caséine : 30 à 40 g) est une option pratique.",
            "Si tu comptes tes macros : plus de glucides les jours de grosse séance, un peu moins les jours de repos, même total sur la semaine.",
        ]),
        Part(title: "Plateau", symbol: "pause.circle", summary: "Le poids ou les charges ne bougent plus depuis trois semaines.", items: [
            "Vérifie d'abord ce que tu notes : huile, sauces, boissons, grignotages et week-ends sont les oublis classiques.",
            "Puis ajuste de 100 à 200 kcal dans le sens voulu, et attends deux à trois semaines avant de juger.",
            "Le sommeil compte autant que l'assiette : 7 à 9 heures pour récupérer et contrôler la faim.",
        ]),
        Part(title: "Performance", symbol: "bolt.heart", summary: "Ce qui a un effet mesuré sur l'entraînement, et ce qui n'en a pas.", items: [
            "Caféine : 3 mg par kg environ 30 à 60 minutes avant la séance aident la force et l'endurance. Pas plus de 400 mg par jour au total (un expresso en contient environ 80), pas en fin de journée, et demande l'avis d'un médecin en cas de grossesse ou de problème cardiaque.",
            "Créatine monohydrate : 3 à 5 g par jour, en continu. Inutile de faire une « charge ».",
            "Bêta-alanine : un petit effet sur les séries longues (plus de 60 secondes) ; elle peut faire picoter la peau, c'est sans danger.",
            "Citrulline, BCAA, « pré-workouts » complexes : peu ou pas de preuves si tes protéines et ta caféine sont déjà là.",
            "Le sel aide à garder l'eau pendant l'effort : ne le supprime pas si tu transpires beaucoup.",
        ]),
    ]

    private static let professional = [
        "Maladie (diabète, maladie des reins, troubles digestifs…), traitement ou grossesse : parle-en à ton médecin avant de changer ton alimentation.",
        "Rapport difficile avec la nourriture, peur de manger, compulsions : un médecin ou un diététicien peut t'aider, sans jugement.",
        "Moins de 18 ans : pas de déficit calorique sans suivi.",
    ]
}
