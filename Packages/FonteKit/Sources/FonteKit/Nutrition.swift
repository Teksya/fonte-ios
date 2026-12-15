// Les besoins du jour (énergie, macros, eau), comme src/nutrition.ts et src/protein.ts du serveur.
// Les chiffres viennent du code ; l'IA ne fait qu'estimer ce qu'on ne trouve pas dans la base d'aliments.
import Foundation

public enum Sex: String, CaseIterable, Codable, Sendable, Identifiable {
    case homme, femme, autre
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .homme: "Homme"
        case .femme: "Femme"
        case .autre: "Autre / ne pas préciser"
        }
    }
}

public enum Goal: String, CaseIterable, Codable, Sendable, Identifiable {
    case muscle, force, perte, forme, reprise
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .muscle: "Prendre du muscle"
        case .force: "Gagner en force"
        case .perte: "Perdre du gras"
        case .forme: "Être en forme"
        case .reprise: "Reprendre le sport"
        }
    }
    /// Variation d'énergie : petit surplus pour le muscle, déficit modéré pour perdre du gras.
    public var energyAdjustment: Double {
        switch self {
        case .muscle: 0.1
        case .force: 0.05
        case .perte: -0.2
        case .forme, .reprise: 0
        }
    }
    /// Protéines par kg : plus en sèche (pour garder le muscle), moins pour simplement rester en forme.
    public var proteinPerKg: Double {
        switch self {
        case .perte: 2
        case .muscle, .force: 1.8
        case .forme, .reprise: 1.6
        }
    }
}

/// L'activité en dehors de la salle : la base de la dépense du jour.
public enum DailyActivity: String, CaseIterable, Codable, Sendable, Identifiable {
    case assis, debout, physique
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .assis: "Plutôt assis"
        case .debout: "Souvent debout"
        case .physique: "Travail physique"
        }
    }
    public var detail: String {
        switch self {
        case .assis: "Bureau, études, télétravail : peu de marche dans la journée."
        case .debout: "Commerce, enseignement, beaucoup de marche."
        case .physique: "Chantier, manutention, livraison à vélo…"
        }
    }
}

public enum Meal: String, CaseIterable, Codable, Sendable, Identifiable {
    case petit_dejeuner, dejeuner, collation, diner
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .petit_dejeuner: "Petit-déjeuner"
        case .dejeuner: "Déjeuner"
        case .collation: "Collation"
        case .diner: "Dîner"
        }
    }
    public var symbol: String {
        switch self {
        case .petit_dejeuner: "sun.horizon"
        case .dejeuner: "sun.max"
        case .collation: "carrot"
        case .diner: "moon"
        }
    }
    /// Le repas probable selon l'heure.
    public static func at(_ date: Date, calendar: Calendar = .current) -> Meal {
        switch calendar.component(.hour, from: date) {
        case 4..<11: .petit_dejeuner
        case 11..<15: .dejeuner
        case 15..<18: .collation
        default: .diner
        }
    }
}

/// Le profil qui sert aux calculs.
public struct BodyProfile: Codable, Sendable, Hashable {
    public var sex: Sex?
    public var birthYear: Int?
    public var heightCm: Double?
    public var goal: Goal?
    public var activity: DailyActivity = .assis
    public var trainingDaysPerWeek: Int = 3
    /// Objectifs choisis à la main (sinon calculés).
    public var kcalCustom: Int?
    public var proteinCustom: Int?

    public init(sex: Sex? = nil, birthYear: Int? = nil, heightCm: Double? = nil, goal: Goal? = nil,
                activity: DailyActivity = .assis, trainingDaysPerWeek: Int = 3, kcalCustom: Int? = nil, proteinCustom: Int? = nil) {
        self.sex = sex; self.birthYear = birthYear; self.heightCm = heightCm; self.goal = goal; self.activity = activity
        self.trainingDaysPerWeek = trainingDaysPerWeek; self.kcalCustom = kcalCustom; self.proteinCustom = proteinCustom
    }
}

public struct Macros: Codable, Sendable, Hashable {
    public var kcal: Double = 0
    public var protein: Double = 0
    public var carbs: Double = 0
    public var fat: Double = 0

    public init(kcal: Double = 0, protein: Double = 0, carbs: Double = 0, fat: Double = 0) {
        self.kcal = kcal; self.protein = protein; self.carbs = carbs; self.fat = fat
    }

    public static func + (a: Macros, b: Macros) -> Macros {
        Macros(kcal: a.kcal + b.kcal, protein: a.protein + b.protein, carbs: a.carbs + b.carbs, fat: a.fat + b.fat)
    }

    public func scaled(_ factor: Double) -> Macros {
        Macros(kcal: (kcal * factor).rounded(), protein: Nutrition.round1(protein * factor),
               carbs: Nutrition.round1(carbs * factor), fat: Nutrition.round1(fat * factor))
    }
}

public struct Needs: Sendable, Hashable {
    /// Ce qui manque pour calculer l'énergie (le sexe n'est pas obligatoire).
    public var missing: [String]
    public var bmr: Double?
    public var factor: Double
    public var maintenance: Double?
    public var kcal: Double?
    public var kcalCustom: Bool
    public var protein: Double
    public var fat: Double?
    public var carbs: Double?
    public var waterL: Double?
}

public enum Nutrition {
    static func round1(_ x: Double) -> Double { (x * 10).rounded() / 10 }
    static func round(_ x: Double, step: Double) -> Double { (x / step).rounded() * step }

    /// Niveau d'activité : l'activité hors salle, plus les jours d'entraînement de la semaine.
    public static func activityFactor(_ activity: DailyActivity, trainingDays: Int) -> Double {
        let base: Double = switch activity {
        case .physique: 1.55
        case .debout: 1.4
        case .assis: 1.25
        }
        return (min(1.9, base + Double(min(7, max(0, trainingDays))) * 0.05) * 100).rounded() / 100
    }

    /// Métabolisme de base (Mifflin-St Jeor). Sans sexe, la moyenne des deux formules.
    public static func basalRate(sex: Sex?, weightKg: Double, heightCm: Double, age: Int) -> Double {
        let common = 10 * weightKg + 6.25 * heightCm - 5 * Double(age)
        let offset: Double = switch sex {
        case .homme: 5
        case .femme: -161
        default: -78
        }
        return (common + offset).rounded()
    }

    /// Protéines du jour, arrondies à 5 g. Sans poids : 120 g.
    public static func proteinGoal(weightKg: Double?, goal: Goal?) -> Double {
        guard let weightKg, weightKg > 0 else { return 120 }
        return round(weightKg * (goal ?? .forme).proteinPerKg, step: 5)
    }

    public static func needs(profile: BodyProfile, weightKg: Double?, now: Date = .now, calendar: Calendar = .current) -> Needs {
        let age = profile.birthYear.map { calendar.component(.year, from: now) - $0 }
        var missing: [String] = []
        if weightKg == nil { missing.append("ton poids") }
        if profile.heightCm == nil { missing.append("ta taille") }
        if age == nil { missing.append("ton année de naissance") }

        let factor = activityFactor(profile.activity, trainingDays: profile.trainingDaysPerWeek)
        var bmr: Double?
        if let weightKg, let height = profile.heightCm, let age { bmr = basalRate(sex: profile.sex, weightKg: weightKg, heightCm: height, age: age) }
        let maintenance = bmr.map { round($0 * factor, step: 10) }
        // Jamais sous le métabolisme de base : un déficit plus fort coûte du muscle.
        var computed: Double?
        if let bmr, let maintenance {
            computed = max(round(bmr, step: 10), round(maintenance * (1 + (profile.goal?.energyAdjustment ?? 0)), step: 10))
        }
        let kcal = profile.kcalCustom.map(Double.init) ?? computed
        let protein = profile.proteinCustom.map(Double.init) ?? proteinGoal(weightKg: weightKg, goal: profile.goal)
        // Lipides : un quart de l'énergie (jamais moins de 0,6 g/kg). Glucides : le reste.
        let fat = kcal.map { (max($0 * 0.25 / 9, (weightKg ?? 0) * 0.6)).rounded() }
        var carbs: Double?
        if let kcal, let fat { carbs = max(0, ((kcal - protein * 4 - fat * 9) / 4).rounded()) }
        let water = weightKg.map { round1($0 * 0.035) }
        return Needs(missing: missing, bmr: bmr, factor: factor, maintenance: maintenance, kcal: kcal,
                     kcalCustom: profile.kcalCustom != nil, protein: protein, fat: fat, carbs: carbs, waterL: water)
    }
}
