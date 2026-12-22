// Le catalogue d'exercices de départ et les programmes tout faits.
import Foundation
// Mêmes données que les migrations 0010, 0013 et 0020 et que src/programs.ts du serveur.

public struct ExerciseTemplate: Sendable, Hashable {
    public let name: String
    public let muscle: Muscle
    public let equipment: Equipment
    public let kind: ExerciseKind
    public let rest: Int
    public let repMin: Int
    public let repMax: Int
    public let increment: Double
    public let level: Level
    public let imageKey: String?
    public let howto: String?

    public init(name: String, muscle: Muscle, equipment: Equipment, kind: ExerciseKind, rest: Int, repMin: Int, repMax: Int,
                increment: Double, level: Level, imageKey: String?, howto: String?) {
        self.name = name; self.muscle = muscle; self.equipment = equipment; self.kind = kind; self.rest = rest
        self.repMin = repMin; self.repMax = repMax; self.increment = increment; self.level = level
        self.imageKey = imageKey; self.howto = howto
    }

    /// Photo de free-exercise-db (domaine public).
    public func imageURL(frame: Int = 0) -> URL? {
        guard let imageKey, let key = imageKey.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: "https://raw.githubusercontent.com/yuhonas/free-exercise-db/main/exercises/\(key)/\(frame).jpg")
    }
}

public enum Catalog {
    public static let exercises: [ExerciseTemplate] = [
        .init(name: "Développé couché", muscle: .pectoraux, equipment: .barre, kind: .weight, rest: 180, repMin: 5, repMax: 8, increment: 2.5, level: .intermediaire, imageKey: "Barbell_Bench_Press_-_Medium_Grip", howto: "Omoplates serrées, pieds au sol. Descends la barre au bas des pectoraux, coudes à 45°, puis pousse."),
        .init(name: "Développé incliné haltères", muscle: .pectoraux, equipment: .halteres, kind: .weight, rest: 120, repMin: 8, repMax: 12, increment: 2, level: .debutant, imageKey: "Incline_Dumbbell_Press", howto: "Banc à 30°. Descends les haltères au niveau du haut des pecs, puis pousse en les rapprochant."),
        .init(name: "Écarté à la poulie", muscle: .pectoraux, equipment: .poulie, kind: .weight, rest: 90, repMin: 10, repMax: 15, increment: 2.5, level: .debutant, imageKey: "Cable_Crossover", howto: "Bras légèrement fléchis et fixes, ramène les poignées devant toi en serrant les pecs."),
        .init(name: "Dips", muscle: .triceps, equipment: .poids_du_corps, kind: .bodyweight, rest: 120, repMin: 6, repMax: 12, increment: 2.5, level: .intermediaire, imageKey: "Dips_-_Triceps_Version", howto: "Descends jusqu'à avoir les bras à 90°, épaules basses, puis remonte. Trop dur : dips assistés ou au banc."),
        .init(name: "Développé militaire", muscle: .epaules, equipment: .barre, kind: .weight, rest: 150, repMin: 5, repMax: 8, increment: 2.5, level: .intermediaire, imageKey: "Barbell_Shoulder_Press", howto: "Debout, abdos et fessiers serrés. Pousse la barre au-dessus de la tête sans cambrer."),
        .init(name: "Élévations latérales", muscle: .epaules, equipment: .halteres, kind: .weight, rest: 60, repMin: 12, repMax: 20, increment: 1, level: .debutant, imageKey: "Side_Lateral_Raise", howto: "Monte les haltères sur les côtés jusqu'aux épaules, coudes légèrement fléchis, sans élan."),
        .init(name: "Oiseau / face pull", muscle: .epaules, equipment: .poulie, kind: .weight, rest: 60, repMin: 12, repMax: 20, increment: 2.5, level: .debutant, imageKey: "Face_Pull", howto: "Corde à hauteur du visage, tire vers le front en écartant les mains, coudes hauts."),
        .init(name: "Tractions", muscle: .dos, equipment: .poids_du_corps, kind: .bodyweight, rest: 150, repMin: 5, repMax: 10, increment: 2.5, level: .intermediaire, imageKey: "Pullups", howto: "Pars bras tendus, tire jusqu'au menton au-dessus de la barre en serrant les omoplates. Trop dur : traction assistée ou tirage vertical."),
        .init(name: "Tirage vertical", muscle: .dos, equipment: .poulie, kind: .weight, rest: 90, repMin: 8, repMax: 12, increment: 5, level: .debutant, imageKey: "Wide-Grip_Lat_Pulldown", howto: "Tire la barre vers le haut de la poitrine, buste légèrement incliné, coudes vers le bas."),
        .init(name: "Rowing barre", muscle: .dos, equipment: .barre, kind: .weight, rest: 120, repMin: 6, repMax: 10, increment: 2.5, level: .intermediaire, imageKey: "Bent_Over_Barbell_Row", howto: "Buste penché à 45°, dos plat. Tire la barre vers le nombril en serrant les omoplates."),
        .init(name: "Rowing haltère", muscle: .dos, equipment: .halteres, kind: .weight, rest: 90, repMin: 8, repMax: 12, increment: 2, level: .debutant, imageKey: "One-Arm_Dumbbell_Row", howto: "Un genou et une main sur le banc, dos plat. Tire l'haltère vers la hanche."),
        .init(name: "Tirage horizontal", muscle: .dos, equipment: .poulie, kind: .weight, rest: 90, repMin: 8, repMax: 12, increment: 5, level: .debutant, imageKey: "Seated_Cable_Rows", howto: "Dos droit, tire la poignée vers le ventre en serrant les omoplates, sans balancer le buste."),
        .init(name: "Soulevé de terre", muscle: .lombaires, equipment: .barre, kind: .weight, rest: 210, repMin: 3, repMax: 6, increment: 5, level: .avance, imageKey: "Barbell_Deadlift", howto: "Barre contre les tibias, dos plat. Pousse le sol avec les jambes, la barre reste collée au corps."),
        .init(name: "Curl barre", muscle: .biceps, equipment: .barre, kind: .weight, rest: 75, repMin: 8, repMax: 12, increment: 2.5, level: .debutant, imageKey: "Barbell_Curl", howto: "Coudes fixes le long du corps, monte la barre sans balancer le buste."),
        .init(name: "Curl marteau", muscle: .biceps, equipment: .halteres, kind: .weight, rest: 60, repMin: 10, repMax: 15, increment: 1, level: .debutant, imageKey: "Hammer_Curls", howto: "Prise neutre (pouces vers le haut), coudes fixes."),
        .init(name: "Extension triceps poulie", muscle: .triceps, equipment: .poulie, kind: .weight, rest: 60, repMin: 10, repMax: 15, increment: 2.5, level: .debutant, imageKey: "Triceps_Pushdown", howto: "Coudes collés au corps, pousse la barre vers le bas jusqu'à tendre les bras."),
        .init(name: "Barre au front", muscle: .triceps, equipment: .barre, kind: .weight, rest: 75, repMin: 8, repMax: 12, increment: 2.5, level: .intermediaire, imageKey: "Lying_Triceps_Press", howto: "Allongé, descends la barre vers le front en ne bougeant que les avant-bras."),
        .init(name: "Squat", muscle: .quadriceps, equipment: .barre, kind: .weight, rest: 180, repMin: 5, repMax: 8, increment: 2.5, level: .intermediaire, imageKey: "Barbell_Squat", howto: "Barre sur les trapèzes, pieds largeur d'épaules. Descends cuisses parallèles au sol, dos droit, genoux dans l'axe des pieds. Trop dur : squat goblet ou presse."),
        .init(name: "Presse à cuisses", muscle: .quadriceps, equipment: .machine, kind: .weight, rest: 120, repMin: 8, repMax: 12, increment: 10, level: .debutant, imageKey: "Leg_Press", howto: "Pieds largeur d'épaules, descends jusqu'à 90° sans décoller le bas du dos."),
        .init(name: "Fentes bulgares", muscle: .quadriceps, equipment: .halteres, kind: .weight, rest: 90, repMin: 8, repMax: 12, increment: 2, level: .intermediaire, imageKey: "Split_Squat_with_Dumbbells", howto: "Pied arrière sur un banc, descends le genou arrière vers le sol, buste droit."),
        .init(name: "Leg extension", muscle: .quadriceps, equipment: .machine, kind: .weight, rest: 60, repMin: 10, repMax: 15, increment: 5, level: .debutant, imageKey: "Leg_Extensions", howto: "Tends les jambes complètement, contrôle la descente."),
        .init(name: "Soulevé de terre roumain", muscle: .ischios, equipment: .barre, kind: .weight, rest: 150, repMin: 6, repMax: 10, increment: 2.5, level: .intermediaire, imageKey: "Romanian_Deadlift", howto: "Jambes presque tendues, pousse les fesses en arrière en gardant le dos plat, barre le long des cuisses."),
        .init(name: "Leg curl", muscle: .ischios, equipment: .machine, kind: .weight, rest: 60, repMin: 10, repMax: 15, increment: 5, level: .debutant, imageKey: "Seated_Leg_Curl", howto: "Ramène les talons sous le siège, contrôle le retour."),
        .init(name: "Hip thrust", muscle: .fessiers, equipment: .barre, kind: .weight, rest: 120, repMin: 8, repMax: 12, increment: 5, level: .intermediaire, imageKey: "Barbell_Hip_Thrust", howto: "Haut du dos sur le banc, pousse les hanches vers le haut en serrant les fessiers."),
        .init(name: "Mollets debout", muscle: .mollets, equipment: .machine, kind: .weight, rest: 60, repMin: 10, repMax: 15, increment: 5, level: .debutant, imageKey: "Standing_Calf_Raises", howto: "Monte sur la pointe des pieds le plus haut possible, descends en étirant."),
        .init(name: "Crunch à la poulie", muscle: .abdos, equipment: .poulie, kind: .weight, rest: 60, repMin: 10, repMax: 15, increment: 2.5, level: .debutant, imageKey: "Cable_Crunch", howto: "À genoux, enroule le buste vers le bas en contractant les abdos, hanches fixes."),
        .init(name: "Gainage", muscle: .abdos, equipment: .poids_du_corps, kind: .time, rest: 60, repMin: 30, repMax: 60, increment: 0, level: .debutant, imageKey: "Plank", howto: "Corps aligné des épaules aux talons, abdos et fessiers serrés, respire."),
        .init(name: "Traction assistée (élastique)", muscle: .dos, equipment: .poids_du_corps, kind: .assisted, rest: 120, repMin: 5, repMax: 10, increment: 0, level: .debutant, imageKey: "Band_Assisted_Pull-Up", howto: "L'élastique aide en bas du mouvement. Prends un élastique moins fort quand tu fais 10 reps propres."),
        .init(name: "Rowing inversé", muscle: .dos, equipment: .poids_du_corps, kind: .bodyweight, rest: 90, repMin: 8, repMax: 12, increment: 0, level: .debutant, imageKey: "Inverted_Row", howto: "Sous une barre basse, corps gainé, tire la poitrine vers la barre. Plus les pieds sont loin, plus c'est dur."),
        .init(name: "Squat goblet", muscle: .quadriceps, equipment: .halteres, kind: .weight, rest: 90, repMin: 8, repMax: 12, increment: 2, level: .debutant, imageKey: "Goblet_Squat", howto: "Haltère contre la poitrine, descends entre tes jambes en gardant le buste droit. Idéal pour apprendre le squat."),
        .init(name: "Pompes", muscle: .pectoraux, equipment: .poids_du_corps, kind: .bodyweight, rest: 90, repMin: 6, repMax: 15, increment: 0, level: .debutant, imageKey: "Pushups", howto: "Corps gainé, poitrine près du sol. Trop dur : mains surélevées sur un banc."),
        .init(name: "Développé couché haltères", muscle: .pectoraux, equipment: .halteres, kind: .weight, rest: 120, repMin: 8, repMax: 12, increment: 2, level: .debutant, imageKey: "Dumbbell_Bench_Press", howto: "Plus facile à apprendre que la barre : descends les haltères au niveau des pecs, pousse."),
        .init(name: "Presse pectorale (machine)", muscle: .pectoraux, equipment: .machine, kind: .weight, rest: 90, repMin: 8, repMax: 12, increment: 5, level: .debutant, imageKey: "Leverage_Chest_Press", howto: "Poignées à hauteur de poitrine, pousse sans décoller le dos du dossier."),
        .init(name: "Développé épaules haltères", muscle: .epaules, equipment: .halteres, kind: .weight, rest: 90, repMin: 8, repMax: 12, increment: 2, level: .debutant, imageKey: "Dumbbell_Shoulder_Press", howto: "Assis dos calé, pousse les haltères au-dessus de la tête sans cambrer."),
        .init(name: "Pont fessier", muscle: .fessiers, equipment: .poids_du_corps, kind: .bodyweight, rest: 60, repMin: 10, repMax: 20, increment: 0, level: .debutant, imageKey: "Butt_Lift_Bridge", howto: "Allongé, pieds au sol, monte les hanches en serrant les fessiers. Ajoute un poids sur les hanches pour progresser."),
        .init(name: "Tapis de course", muscle: .cardio, equipment: .machine, kind: .cardio, rest: 60, repMin: 10, repMax: 40, increment: 0, level: .debutant, imageKey: nil, howto: "Marche rapide ou course. Commence par 5 minutes faciles, puis tiens une allure où tu peux encore dire une phrase."),
        .init(name: "Vélo", muscle: .cardio, equipment: .machine, kind: .cardio, rest: 60, repMin: 10, repMax: 40, increment: 0, level: .debutant, imageKey: nil, howto: "Vélo d'appartement ou de route. Selle à hauteur de hanche, jambe presque tendue en bas."),
        .init(name: "Rameur", muscle: .cardio, equipment: .machine, kind: .cardio, rest: 60, repMin: 10, repMax: 40, increment: 0, level: .debutant, imageKey: nil, howto: "Pousse d'abord avec les jambes, puis le buste, puis tire les bras ; reviens dans l'ordre inverse. Dos droit."),
        .init(name: "Vélo elliptique", muscle: .cardio, equipment: .machine, kind: .cardio, rest: 60, repMin: 10, repMax: 40, increment: 0, level: .debutant, imageKey: nil, howto: "Mouvement fluide, sans à-coups, talons posés. Sollicite peu les articulations."),
    ]

    public static func exercise(named name: String) -> ExerciseTemplate? { exercises.first { $0.name == name } }
}

/// Un exercice d'une séance type : nom dans le catalogue, séries, fourchette de reps, repos en secondes.
public struct ProgramItem: Sendable, Hashable {
    public let exercise: String, sets: Int, repMin: Int, repMax: Int, rest: Int
    init(_ exercise: String, _ sets: Int, _ repMin: Int, _ repMax: Int, _ rest: Int) {
        self.exercise = exercise; self.sets = sets; self.repMin = repMin; self.repMax = repMax; self.rest = rest
    }
}

public struct ProgramRoutine: Sendable, Hashable {
    public let name: String
    public let items: [ProgramItem]
}

public struct Program: Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    public let summary: String
    public let routines: [ProgramRoutine]
    /// Programme en cycles : semaines de progression avant la semaine de décharge. Nil : pas de cycle prévu.
    public let cycleWeeks: Int?

    init(id: String, title: String, summary: String, routines: [ProgramRoutine], cycleWeeks: Int? = nil) {
        self.id = id; self.title = title; self.summary = summary; self.routines = routines; self.cycleWeeks = cycleWeeks
    }

    public static let all: [Program] = [
        Program(id: "full_body_debutant", title: "Full body débutant · 3 j/sem.",
                summary: "Deux séances A/B en alternance, machines et haltères, faciles à apprendre. Idéal pour commencer.", routines: [
            .init(name: "Full body A", items: [.init("Presse à cuisses", 3, 10, 12, 120), .init("Développé couché haltères", 3, 8, 12, 120), .init("Tirage vertical", 3, 10, 12, 90), .init("Leg curl", 3, 10, 12, 90), .init("Élévations latérales", 2, 12, 15, 60), .init("Gainage", 2, 30, 60, 60)]),
            .init(name: "Full body B", items: [.init("Squat goblet", 3, 8, 12, 120), .init("Presse pectorale (machine)", 3, 10, 12, 90), .init("Tirage horizontal", 3, 10, 12, 90), .init("Pont fessier", 3, 10, 15, 90), .init("Curl marteau", 2, 10, 12, 60), .init("Extension triceps poulie", 2, 10, 12, 60)]),
        ]),
        Program(id: "full_body_maison", title: "Poids du corps · 3 j/sem.",
                summary: "Sans matériel (ou presque) : pompes, rowing inversé, squats goblet. Pour la maison ou une salle peu équipée.", routines: [
            .init(name: "Maison A", items: [.init("Squat goblet", 3, 10, 15, 90), .init("Pompes", 3, 8, 15, 90), .init("Rowing inversé", 3, 8, 12, 90), .init("Pont fessier", 3, 12, 20, 60), .init("Gainage", 3, 30, 60, 60)]),
            .init(name: "Maison B", items: [.init("Fentes bulgares", 3, 8, 12, 90), .init("Traction assistée (élastique)", 3, 5, 10, 120), .init("Développé épaules haltères", 3, 8, 12, 90), .init("Rowing haltère", 3, 8, 12, 90), .init("Curl marteau", 2, 10, 15, 60)]),
        ]),
        Program(id: "haut_bas", title: "Haut / Bas · 4 j/sem.",
                summary: "Haut A, Bas A, Haut B, Bas B : chaque muscle deux fois par semaine, bon équilibre force et volume.", routines: [
            .init(name: "Haut A", items: [.init("Développé couché", 4, 6, 8, 180), .init("Rowing barre", 4, 6, 8, 150), .init("Développé épaules haltères", 3, 8, 12, 120), .init("Tirage vertical", 3, 8, 12, 90), .init("Curl barre", 2, 10, 12, 60), .init("Extension triceps poulie", 2, 10, 12, 60)]),
            .init(name: "Bas A", items: [.init("Squat", 4, 5, 8, 180), .init("Soulevé de terre roumain", 3, 8, 10, 150), .init("Leg extension", 3, 10, 15, 90), .init("Leg curl", 3, 10, 15, 90), .init("Mollets debout", 3, 10, 15, 60)]),
            .init(name: "Haut B", items: [.init("Développé incliné haltères", 4, 8, 10, 150), .init("Tractions", 4, 6, 10, 150), .init("Écarté à la poulie", 3, 12, 15, 60), .init("Rowing haltère", 3, 8, 12, 90), .init("Élévations latérales", 3, 12, 15, 60), .init("Curl marteau", 2, 10, 12, 60)]),
            .init(name: "Bas B", items: [.init("Presse à cuisses", 4, 8, 12, 150), .init("Hip thrust", 3, 8, 12, 120), .init("Fentes bulgares", 3, 8, 12, 90), .init("Leg curl", 3, 10, 15, 90), .init("Crunch à la poulie", 3, 10, 15, 60)]),
        ]),
        Program(id: "ppl", title: "Push / Pull / Legs · 3 ou 6 j/sem.",
                summary: "Poussée, tirage, jambes. En 6 jours, chaque muscle deux fois par semaine : pour les intermédiaires.", routines: [
            .init(name: "Push", items: [.init("Développé couché", 4, 6, 10, 180), .init("Développé militaire", 3, 6, 10, 150), .init("Développé incliné haltères", 3, 8, 12, 120), .init("Élévations latérales", 3, 12, 15, 60), .init("Extension triceps poulie", 3, 10, 12, 60)]),
            .init(name: "Pull", items: [.init("Tractions", 4, 6, 10, 150), .init("Rowing barre", 3, 6, 10, 150), .init("Tirage horizontal", 3, 10, 12, 90), .init("Oiseau / face pull", 3, 12, 15, 60), .init("Curl barre", 3, 8, 12, 60), .init("Curl marteau", 2, 10, 12, 60)]),
            .init(name: "Legs", items: [.init("Squat", 4, 6, 10, 180), .init("Soulevé de terre roumain", 3, 8, 10, 150), .init("Presse à cuisses", 3, 10, 12, 120), .init("Leg curl", 3, 10, 12, 90), .init("Mollets debout", 4, 10, 15, 60), .init("Crunch à la poulie", 3, 10, 15, 60)]),
        ]),
        Program(id: "force_5x5", title: "Force 5×5 · 3 j/sem.",
                summary: "Squat à chaque séance, développé couché / militaire et soulevés en alternance : priorité aux charges lourdes.", routines: [
            .init(name: "5×5 A", items: [.init("Squat", 5, 5, 5, 180), .init("Développé couché", 5, 5, 5, 180), .init("Rowing barre", 5, 5, 5, 150), .init("Gainage", 2, 30, 60, 60)]),
            .init(name: "5×5 B", items: [.init("Squat", 5, 5, 5, 180), .init("Développé militaire", 5, 5, 5, 180), .init("Soulevé de terre", 1, 5, 5, 240), .init("Tractions", 3, 5, 8, 150)]),
        ]),
        Program(id: "fessiers", title: "Fessiers et bas du corps · 3 j/sem.",
                summary: "Deux séances centrées sur les fessiers et les cuisses, une séance de haut du corps pour garder l'équilibre.", routines: [
            .init(name: "Fessiers A", items: [.init("Hip thrust", 4, 8, 12, 150), .init("Fentes bulgares", 3, 8, 12, 90), .init("Soulevé de terre roumain", 3, 8, 10, 150), .init("Leg curl", 3, 10, 15, 60), .init("Gainage", 3, 30, 60, 60)]),
            .init(name: "Haut du corps", items: [.init("Développé couché haltères", 3, 8, 12, 120), .init("Tirage vertical", 3, 8, 12, 90), .init("Développé épaules haltères", 3, 8, 12, 90), .init("Tirage horizontal", 3, 8, 12, 90), .init("Élévations latérales", 3, 12, 15, 60)]),
            .init(name: "Fessiers B", items: [.init("Presse à cuisses", 4, 8, 12, 120), .init("Hip thrust", 3, 10, 15, 120), .init("Squat goblet", 3, 10, 12, 90), .init("Pont fessier", 3, 12, 20, 60), .init("Mollets debout", 3, 10, 15, 60)]),
        ]),
        Program(id: "halteres", title: "Haltères seuls · 3 j/sem.",
                summary: "Deux séances A/B en alternance avec une paire d'haltères et un banc : tout le corps, à la maison ou en voyage.", routines: [
            .init(name: "Haltères A", items: [.init("Squat goblet", 4, 8, 12, 90), .init("Développé couché haltères", 4, 8, 12, 120), .init("Rowing haltère", 4, 8, 12, 90), .init("Élévations latérales", 3, 12, 15, 60), .init("Curl marteau", 3, 10, 15, 60)]),
            .init(name: "Haltères B", items: [.init("Fentes bulgares", 4, 8, 12, 90), .init("Développé épaules haltères", 4, 8, 12, 90), .init("Rowing haltère", 3, 10, 12, 90), .init("Développé incliné haltères", 3, 8, 12, 120), .init("Pont fessier", 3, 12, 20, 60), .init("Gainage", 2, 30, 60, 60)]),
        ]),
        Program(id: "force_volume", title: "Force et volume · 4 j/sem.",
                summary: "Deux séances lourdes puis deux séances plus longues et plus légères : pour les intermédiaires qui veulent les deux.", routines: [
            .init(name: "Force haut", items: [.init("Développé couché", 5, 3, 5, 210), .init("Rowing barre", 5, 4, 6, 180), .init("Développé militaire", 3, 4, 6, 180), .init("Tractions", 3, 5, 8, 150)]),
            .init(name: "Force bas", items: [.init("Squat", 5, 3, 5, 210), .init("Soulevé de terre", 3, 3, 5, 240), .init("Presse à cuisses", 3, 6, 8, 150), .init("Gainage", 3, 30, 60, 60)]),
            .init(name: "Volume haut", items: [.init("Développé incliné haltères", 4, 8, 12, 120), .init("Tirage horizontal", 4, 8, 12, 90), .init("Écarté à la poulie", 3, 12, 15, 60), .init("Élévations latérales", 4, 12, 20, 60), .init("Curl marteau", 3, 10, 15, 60), .init("Extension triceps poulie", 3, 10, 15, 60)]),
            .init(name: "Volume bas", items: [.init("Hip thrust", 4, 8, 12, 120), .init("Fentes bulgares", 3, 8, 12, 90), .init("Leg curl", 4, 10, 15, 60), .init("Leg extension", 3, 12, 15, 60), .init("Mollets debout", 4, 10, 15, 60), .init("Crunch à la poulie", 3, 10, 15, 60)]),
        ], cycleWeeks: 4),
    ]
}
