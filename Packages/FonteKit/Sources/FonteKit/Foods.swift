// La base d'aliments : recherche sans accents, portions habituelles, et ce qu'apporte une quantité.
// Comme src/foods.ts du serveur. Les valeurs sont pour 100 g (Ciqual, Anses 2025, ou étiquette Open Food Facts).
import Foundation

public enum Foods {
    public static let ciqualSource = "Anses. 2025. Table de composition nutritionnelle des aliments Ciqual (Licence Ouverte 2.0)."

    /// Minuscules, sans accents ni ponctuation : ce que compare la recherche.
    public static func searchable(_ text: String) -> String {
        let folded = text.replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "Œ", with: "oe")
            .replacingOccurrences(of: "æ", with: "ae")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
            .lowercased()
        var out = ""
        var lastWasSpace = true
        for scalar in folded.unicodeScalars {
            if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) {
                out.unicodeScalars.append(scalar)
                lastWasSpace = false
            } else if !lastWasSpace {
                out.append(" ")
                lastWasSpace = true
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// Les mots d'une recherche (6 au plus).
    public static func words(_ term: String) -> [String] {
        Array(searchable(term).split(separator: " ").map(String.init).prefix(6))
    }

    public struct Portion: Sendable, Hashable, Identifiable {
        public let label: String
        public let grams: Double
        public var id: String { label }
        public init(label: String, grams: Double) { self.label = label; self.grams = grams }
    }

    private struct Rule: Sendable {
        let match: String
        let not: String?
        let label: String
        let grams: Double
    }

    /// Les portions des aliments courants, pour ne pas avoir à peser un œuf.
    private static let rules: [Rule] = [
        .init(match: #"^oeuf (entier|dur|poche|a la coque|au plat|brouille)|^oeuf$|^oeuf cru|^oeuf de poule"#, not: "blanc|jaune|poudre", label: "1 œuf", grams: 50),
        .init(match: "^omelette", not: nil, label: "omelette de 2 œufs", grams: 120),
        .init(match: "^oeuf blanc|blanc d oeuf", not: nil, label: "1 blanc d'œuf", grams: 33),
        .init(match: "^pain de mie", not: nil, label: "1 tranche", grams: 25),
        .init(match: "^pain|^baguette", not: "mie|epices|chapelure", label: "1 tranche", grams: 30),
        .init(match: "^baguette", not: nil, label: "1/4 de baguette", grams: 60),
        .init(match: "^huile", not: nil, label: "1 c. à soupe", grams: 10),
        .init(match: "^huile", not: nil, label: "1 c. à café", grams: 4),
        .init(match: "^beurre", not: "cacahuete|arachide|amande|cacao", label: "1 noisette", grams: 10),
        .init(match: "^beurre de cacahuete|^beurre d arachide|^puree d arachide", not: nil, label: "1 c. à soupe", grams: 15),
        .init(match: "^yaourt|^yogourt", not: nil, label: "1 pot", grams: 125),
        .init(match: "^fromage blanc|^skyr", not: nil, label: "1 pot", grams: 100),
        .init(match: "^lait", not: "poudre|concentre|coco", label: "1 verre (200 ml)", grams: 206),
        .init(match: "^lait", not: "poudre|concentre|coco", label: "1 bol (300 ml)", grams: 309),
        .init(match: "^pomme crue|^pomme pulpe et peau|^pomme$", not: nil, label: "1 pomme", grams: 150),
        .init(match: "^banane", not: "seche|chips|plantain", label: "1 banane", grams: 120),
        .init(match: "^orange", not: "jus", label: "1 orange", grams: 150),
        .init(match: "^kiwi", not: nil, label: "1 kiwi", grams: 75),
        .init(match: "^jambon", not: nil, label: "1 tranche", grams: 40),
        .init(match: "^(emmental|comte|cheddar|gouda|mimolette|beaufort|camembert|brie|chevre|roquefort|tomme|raclette|fromage)", not: "blanc|frais a tartiner", label: "1 portion", grams: 30),
        .init(match: "^(riz|pates|spaghetti|semoule|quinoa|boulgour|lentille|pois chiche|haricot).*cuit", not: nil, label: "1 assiette", grams: 200),
        .init(match: "^(riz|pates|spaghetti|semoule|quinoa|boulgour|lentille).*(cru|sec)", not: nil, label: "1 portion (crue)", grams: 80),
        .init(match: "^flocons d avoine|^avoine", not: nil, label: "1 bol", grams: 50),
        .init(match: "^sucre", not: "glace|vanill", label: "1 morceau", grams: 5),
        .init(match: "^miel", not: nil, label: "1 c. à café", grams: 7),
        .init(match: "^confiture", not: nil, label: "1 c. à soupe", grams: 15),
        .init(match: "^boeuf steak hache|^steak hache", not: nil, label: "1 steak haché", grams: 100),
        .init(match: "^poulet (filet|blanc|escalope)|^dinde (filet|escalope)", not: nil, label: "1 filet", grams: 120),
        .init(match: "^pomme de terre", not: "chips|puree|frite", label: "1 pomme de terre", grams: 100),
        .init(match: "^thon", not: nil, label: "1 petite boîte", grams: 100),
        .init(match: "^amande|^noix|^noisette|^cajou|^pistache", not: "lait|beurre|puree|huile", label: "1 poignée", grams: 25),
        .init(match: "^chocolat", not: "boisson|poudre|lait chocolate", label: "1 carré", grams: 5),
    ]

    private static func matches(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    public static func portions(for name: String) -> [Portion] {
        let text = searchable(name)
        var seen = Set<String>()
        return rules.filter { matches($0.match, text) && !($0.not.map { matches($0, text) } ?? false) }
            .filter { seen.insert($0.label).inserted }
            .map { Portion(label: $0.label, grams: $0.grams) }
    }

    /// Ce qu'apporte une quantité en grammes d'un aliment donné pour 100 g.
    public static func amount(per100: Macros, grams: Double) -> Macros {
        per100.scaled(max(0, grams) / 100)
    }

    /// « Poulet, filet, cuit, 120 g » ou « Banane, 2 × 1 banane ».
    public static func label(name: String, grams: Double, portion: Portion?, count: Double) -> String {
        let what = portion.map { "\(Format.number(count)) × \($0.label)" } ?? "\(Format.number(grams)) g"
        return String("\(name), \(what)".prefix(120))
    }
}

/// Un produit Open Food Facts (scan du code-barres), réduit à ce qui sert.
public struct OpenFoodFactsProduct: Decodable, Sendable {
    public struct Nutriments: Decodable, Sendable {
        public let kcal: Double?
        public let protein: Double?
        public let carbs: Double?
        public let fat: Double?
        enum CodingKeys: String, CodingKey {
            case kcal = "energy-kcal_100g", protein = "proteins_100g", carbs = "carbohydrates_100g", fat = "fat_100g"
        }
    }
    public let productName: String?
    public let brands: String?
    public let servingQuantity: Double?
    public let nutriments: Nutriments?

    enum CodingKeys: String, CodingKey {
        case productName = "product_name", brands, servingQuantity = "serving_quantity", nutriments
    }

    public struct Response: Decodable, Sendable {
        public let status: Int
        public let product: OpenFoodFactsProduct?
    }

    public var displayName: String {
        let name = (productName?.isEmpty == false ? productName! : "Produit sans nom")
        if let brands, !brands.isEmpty { return "\(name) (\(brands.split(separator: ",").first.map(String.init) ?? brands))" }
        return name
    }

    public var per100: Macros? {
        guard let n = nutriments, let kcal = n.kcal else { return nil }
        return Macros(kcal: kcal, protein: n.protein ?? 0, carbs: n.carbs ?? 0, fat: n.fat ?? 0)
    }

    public static func url(barcode: String) -> URL? {
        let digits = barcode.filter(\.isNumber)
        guard (8...14).contains(digits.count) else { return nil }
        return URL(string: "https://world.openfoodfacts.org/api/v2/product/\(digits).json?fields=product_name,brands,serving_quantity,nutriments")
    }
}
