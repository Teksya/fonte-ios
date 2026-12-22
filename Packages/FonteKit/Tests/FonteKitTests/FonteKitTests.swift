import Foundation
import Testing
@testable import FonteKit

@Suite struct TrainingTests {
    @Test func e1rmMatchesTheServer() {
        #expect(Training.e1rm(weight: 100, reps: 1) == 100)
        #expect(Training.e1rm(weight: 100, reps: 5) == 116.7)
        #expect(Training.e1rm(weight: 100, reps: 30) == 150) // plafonné à 15 reps
        #expect(Training.e1rm(weight: 0, reps: 5) == 0)
    }

    @Test func plates() {
        #expect(Training.plates(total: 100) == [25, 15])
        #expect(Training.plates(total: 62.5) == [20, 1.25])
        #expect(Training.plates(total: 20) == nil)
        #expect(Training.plates(total: 21) == nil)
    }

    @Test func warmupClimbsBelowTheTarget() {
        let sets = Training.warmup(target: 100)
        #expect(sets.first?.weight == 20)
        #expect(sets.allSatisfy { $0.weight < 100 })
        #expect(Training.warmup(target: 20).isEmpty)
        // Juste au-dessus de la barre : la barre à vide seule ne compte pas, un palier reste.
        #expect(!Training.warmup(target: 25).isEmpty)
        // Haltères de 16 kg : pas de barre à vide, des paliers au pas de 2 kg.
        let dumbbells = Training.warmup(target: 16, bar: nil, step: 2)
        #expect(dumbbells.map(\.weight) == [6, 10, 12])
        #expect(Training.warmup(target: 2, bar: nil, step: 2).isEmpty)
    }

    @Test func frenchFormat() {
        #expect(Format.number(82.5) == "82,5")
        #expect(Format.set(kind: .weight, weight: 80, reps: 8) == "80 × 8")
        #expect(Format.clock(95) == "1:35")
    }
}

@Suite struct ProgressionTests {
    @Test func everySetAtTheTopAddsWeight() {
        let s = Progression.suggest(kind: .weight, increment: 2.5, repMin: 5, repMax: 8,
                                    previous: [.init(weight: 80, reps: 8), .init(weight: 80, reps: 8)])
        #expect(s?.weight == 82.5)
        #expect(s?.reps == 5)
    }

    @Test func otherwiseOneMoreRep() {
        let s = Progression.suggest(kind: .weight, increment: 2.5, repMin: 5, repMax: 8,
                                    previous: [.init(weight: 80, reps: 8), .init(weight: 80, reps: 6)])
        #expect(s?.weight == 80)
        #expect(s?.reps == 7)
    }

    @Test func rpeTenKeepsTheWeight() {
        let s = Progression.suggest(kind: .weight, increment: 2.5, repMin: 5, repMax: 8,
                                    previous: [.init(weight: 80, reps: 8, rpe: 10)])
        #expect(s?.weight == 80)
    }

    @Test func warmupsAreIgnored() {
        let s = Progression.suggest(kind: .weight, increment: 2.5, repMin: 5, repMax: 8,
                                    previous: [.init(weight: 20, reps: 10, type: .warmup)])
        #expect(s == nil)
    }

    @Test func plankAddsFiveSeconds() {
        let s = Progression.suggest(kind: .time, increment: 0, repMin: 30, repMax: 60, previous: [.init(weight: nil, reps: 45)])
        #expect(s?.reps == 50)
    }
}

@Suite struct RecordsTests {
    @Test func firstSetIsNotARecordButTheNextBetterOneIs() {
        var records = PersonalRecords()
        #expect(records.absorb(.init(date: .now, weight: 80, reps: 8)).isEmpty)
        #expect(records.absorb(.init(date: .now, weight: 85, reps: 8)).contains(.weight))
        #expect(records.absorb(.init(date: .now, weight: 60, reps: 5, type: .warmup)).isEmpty)
        #expect(records.byReps[8] == 85)
    }

    @Test func repRecordOnlyWhenOneExistedAndMaxWeightIsNotBeaten() {
        var records = PersonalRecords()
        records.absorb(.init(date: .now, weight: 100, reps: 5))
        #expect(!records.absorb(.init(date: .now, weight: 70, reps: 10)).contains(.reps))
        let beaten = records.absorb(.init(date: .now, weight: 72.5, reps: 10))
        #expect(beaten.contains(.reps))
        #expect(!beaten.contains(.weight))
        #expect(!records.absorb(.init(date: .now, weight: 105, reps: 5)).contains(.reps))
    }
}

@Suite struct CatalogTests {
    @Test func everyProgramExerciseIsInTheCatalog() {
        for program in Program.all {
            for routine in program.routines {
                for item in routine.items {
                    #expect(Catalog.exercise(named: item.exercise) != nil, "\(item.exercise) manque au catalogue")
                }
            }
        }
    }

    @Test func namesAreUnique() {
        #expect(Set(Catalog.exercises.map(\.name)).count == Catalog.exercises.count)
    }
}

@Suite struct NutritionTests {
    @Test func basalRateMatchesTheServer() {
        // 10 × 80 + 6,25 × 180 − 5 × 30 + 5
        #expect(Nutrition.basalRate(sex: .homme, weightKg: 80, heightCm: 180, age: 30) == 1780)
        #expect(Nutrition.basalRate(sex: nil, weightKg: 80, heightCm: 180, age: 30) == 1697)
    }

    @Test func activityFactor() {
        #expect(Nutrition.activityFactor(.assis, trainingDays: 3) == 1.4)
        #expect(Nutrition.activityFactor(.physique, trainingDays: 7) == 1.9)
    }

    @Test func needsForABulk() {
        let profile = BodyProfile(sex: .homme, birthYear: 1996, heightCm: 180, goal: .muscle, activity: .assis, trainingDaysPerWeek: 3)
        let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 15))!
        let needs = Nutrition.needs(profile: profile, weightKg: 80, now: date)
        #expect(needs.missing.isEmpty)
        #expect(needs.maintenance == 2490) // 1780 × 1,4 = 2492 → 2490
        #expect(needs.kcal == 2740)        // +10 %
        #expect(needs.protein == 145)      // 80 × 1,8 = 144 → 145
        #expect(needs.waterL == 2.8)
        #expect((needs.carbs ?? 0) > 0)
    }

    @Test func missingProfile() {
        let needs = Nutrition.needs(profile: BodyProfile(), weightKg: nil)
        #expect(needs.kcal == nil)
        #expect(needs.protein == 120)
        #expect(needs.missing.count == 3)
    }
}

@Suite struct FoodsTests {
    @Test func searchIgnoresAccents() {
        #expect(Foods.searchable("Œuf entier, cuit dur") == "oeuf entier cuit dur")
        #expect(Foods.searchable("Pâtes alimentaires cuites") == "pates alimentaires cuites")
    }

    @Test func usualPortions() {
        #expect(Foods.portions(for: "Œuf entier, cuit dur").map(\.label) == ["1 œuf"])
        #expect(Foods.portions(for: "Blanc d'œuf, cru").contains { $0.label == "1 blanc d'œuf" })
        #expect(Foods.portions(for: "Lait demi-écrémé, UHT").count == 2)
        #expect(Foods.portions(for: "Lait de coco").isEmpty)
    }

    @Test func amountScales() {
        let m = Foods.amount(per100: Macros(kcal: 165, protein: 31, carbs: 0, fat: 3.6), grams: 120)
        #expect(m.kcal == 198)
        #expect(m.protein == 37.2)
    }

    @Test func barcodeURL() {
        #expect(OpenFoodFactsProduct.url(barcode: "3017620422003") != nil)
        #expect(OpenFoodFactsProduct.url(barcode: "123") == nil)
    }
}

@Suite struct AdaptiveTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func day(_ n: Int) -> Date { now.addingTimeInterval(-Double(n) * 86_400) }

    @Test func stableWeightMeansMaintenanceIsWhatYouEat() {
        let intakes = (0..<21).map { DailyIntake(day: day($0), kcal: 2500) }
        let weighIns = (0..<35).map { WeighIn(date: day($0), kg: 80) }
        let estimate = Adaptive.estimate(intakes: intakes, weighIns: weighIns, now: now)
        #expect(estimate?.maintenance == 2500)
        #expect(estimate?.weeklyChange == 0)
    }

    @Test func losingWeightMeansMaintenanceIsHigher() {
        // 0,5 kg par semaine de perte en mangeant 2000 : maintien ≈ 2000 + 550.
        let intakes = (0..<21).map { DailyIntake(day: day($0), kcal: 2000) }
        let weighIns = (0..<60).map { WeighIn(date: day($0), kg: 80 + Double($0) * 0.5 / 7) }
        let estimate = Adaptive.estimate(intakes: intakes, weighIns: weighIns, now: now)
        #expect(estimate != nil)
        #expect((estimate?.maintenance ?? 0) > 2400)
        #expect((estimate?.maintenance ?? 0) < 2700)
    }

    @Test func notEnoughData() {
        let intakes = (0..<5).map { DailyIntake(day: day($0), kcal: 2000) }
        #expect(Adaptive.estimate(intakes: intakes, weighIns: [], now: now) == nil)
    }
}

@Suite struct VoiceTests {
    @Test func spokenSetsAreUnderstood() {
        #expect(SpokenSet.parse("80 kilos, 8 reps, effort 8") == SpokenSet(weight: 80, reps: 8, rpe: 8))
        #expect(SpokenSet.parse("62,5 kg 10 fois") == SpokenSet(weight: 62.5, reps: 10))
        #expect(SpokenSet.parse("quatre-vingt-cinq kilos huit répétitions effort neuf et demi") == SpokenSet(weight: 85, reps: 8, rpe: 9.5))
        #expect(SpokenSet.parse("soixante-douze kilos et demi, dix reps") == SpokenSet(weight: 72.5, reps: 10))
        #expect(SpokenSet.parse("100 x 5") == SpokenSet(weight: 100, reps: 5))
        #expect(SpokenSet.parse("40 12") == SpokenSet(weight: 40, reps: 12))
        #expect(SpokenSet.parse("45 secondes") == SpokenSet(reps: 45))
        #expect(SpokenSet.parse("12 reps à 20 kilos RPE 7") == SpokenSet(weight: 20, reps: 12, rpe: 7))
    }
}

@Suite struct StrengthTests {
    @Test func benchAt100KgFor80KgManIsNoviceHalfwayToIntermediate() {
        let bench = Strength.lifts.first { $0.exercise == "Développé couché" }!
        let result = Strength.level(bench, oneRepMax: 80, bodyWeight: 80, sex: .homme)!
        #expect(result.level == .novice)
        #expect(result.next?.level == .intermediaire)
        #expect(result.next?.oneRepMax == 100)
        #expect(abs(result.progress - 0.5) < 0.001)
    }

    @Test func eliteHasNoNextLevelAndWomenHaveTheirOwnThresholds() {
        let squat = Strength.lifts.first { $0.exercise == "Squat" }!
        #expect(Strength.level(squat, oneRepMax: 240, bodyWeight: 80, sex: .homme)?.next == nil)
        #expect(Strength.level(squat, oneRepMax: 80, bodyWeight: 60, sex: .femme)?.level == .intermediaire)
        #expect(Strength.level(squat, oneRepMax: 40, bodyWeight: 80, sex: .homme)?.level == .debutant)
    }

    @Test func everyLiftIsInTheCatalog() {
        for lift in Strength.lifts { #expect(Catalog.exercise(named: lift.exercise) != nil) }
    }
}

@Suite struct DeloadTests {
    let calendar: Calendar = { var c = Calendar(identifier: .iso8601); c.timeZone = TimeZone(identifier: "Europe/Paris")!; return c }()
    func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: "\(text)T12:00:00+01:00")! }

    @Test func fourWeeksThenADeloadWeekThenItStartsAgain() {
        let start = date("2026-12-16") // un mercredi : le cycle part du lundi 14
        #expect(Deload.week(of: date("2026-12-14"), start: start, weeks: 4, calendar: calendar) == 1)
        #expect(Deload.week(of: date("2027-01-04"), start: start, weeks: 4, calendar: calendar) == 4)
        #expect(Deload.isDeloadWeek(date("2027-01-11"), start: start, weeks: 4, calendar: calendar))
        #expect(Deload.isDeloadWeek(date("2027-01-17"), start: start, weeks: 4, calendar: calendar))
        #expect(Deload.week(of: date("2027-01-18"), start: start, weeks: 4, calendar: calendar) == 1)
        #expect(!Deload.isDeloadWeek(date("2027-01-11"), start: start, weeks: 0, calendar: calendar))
    }

    @Test func deloadTakesTenPercentOffTheLoadAndOneSet() {
        let s = Suggestion(weight: 100, reps: 6, text: "")
        #expect(Deload.lighten(s, kind: .weight)?.weight == 90)
        #expect(Deload.lighten(s, kind: .assisted)?.weight == 100)
        #expect(Deload.sets(4) == 3)
        #expect(Deload.sets(2) == 2)
    }
}

@Suite struct GoalTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func points(_ values: [Double], every days: Double = 7) -> [GoalPoint] {
        values.enumerated().map { index, value in
            GoalPoint(date: now.addingTimeInterval(-Double(values.count - 1 - index) * days * 86_400), value: value)
        }
    }

    @Test func progressWorksBothWays() {
        #expect(Goals.progress(start: 80, current: 90, target: 100) == 0.5)
        #expect(Goals.progress(start: 80, current: 77.5, target: 75) == 0.5)
        #expect(Goals.progress(start: 80, current: 70, target: 100) == 0)
        #expect(Goals.reached(start: 80, current: 100, target: 100))
        #expect(!Goals.reached(start: 80, current: 76, target: 75))
        #expect(Goals.reached(start: 80, current: 74.8, target: 75))
    }

    @Test func aSteadyPaceGivesADate() {
        // +2 kg par semaine, 90 aujourd'hui : 100 dans 5 semaines.
        let date = Goals.projection(points([82, 84, 86, 88, 90]), target: 100, now: now)
        #expect(date.map { abs($0.timeIntervalSince(now) / 86_400 - 35) < 0.01 } == true)
    }

    @Test func noDateWithoutEnoughProof() {
        #expect(Goals.projection(points([84, 86, 88]), target: 100, now: now) == nil)
        #expect(Goals.projection(points([84, 86, 88, 90], every: 2), target: 100, now: now) == nil)
        #expect(Goals.projection(points([90, 90, 90, 90]), target: 100, now: now) == nil)
        #expect(Goals.projection(points([90, 88, 86, 84]), target: 100, now: now) == nil)
        #expect(Goals.projection(points([80, 80.1, 80.2, 80.3]), target: 140, now: now) == nil)
    }
}

@Suite struct WeeklyVolumeTests {
    @Test func plannedWorkoutsCount() {
        // 1 séance faite sur 3 : les deux suivantes de la rotation comptent, dans l'ordre.
        let gaps = WeeklyVolume.gaps(done: [.pectoraux: 4], workouts: 1, days: 3, rotation: [[.dos: 6], [.pectoraux: 6, .quadriceps: 3]])
        #expect(gaps.map(\.muscle) == [.epaules, .ischios, .quadriceps, .dos])
        #expect(gaps.map(\.missing) == [10, 10, 7, 4])
    }

    @Test func nothingPlannedOnceTheWeekIsDone() {
        let gaps = WeeklyVolume.gaps(done: [.dos: 6, .pectoraux: 8], workouts: 3, days: 3, rotation: [[.dos: 6]])
        #expect(gaps.first(where: { $0.muscle == .dos })?.missing == 4)
        // 2 séries de moins que le repère : trop peu pour en parler.
        #expect(!gaps.contains { $0.muscle == .pectoraux })
    }
}

@Suite struct SharedRoutineTests {
    private let routine = SharedRoutine(name: "Haut A", items: [
        .init(name: "Développé couché", muscle: .pectoraux, equipment: .barre, kind: .weight, sets: 4, repMin: 6, repMax: 8, rest: 180, superset: "A"),
        .init(name: "Gainage", muscle: .abdos, equipment: .poids_du_corps, kind: .time, sets: 2, repMin: 30, repMax: 60, rest: 60),
    ])

    @Test func roundTrip() {
        #expect(SharedRoutine(code: routine.code) == routine)
        #expect(routine.code.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
    }

    @Test func badCodesAreRefused() {
        #expect(SharedRoutine(code: "") == nil)
        #expect(SharedRoutine(code: "pas-un-code") == nil)
        #expect(SharedRoutine(code: SharedRoutine(name: "Vide", items: []).code) == nil)
    }

    @Test func valuesAreBounded() {
        let wild = SharedRoutine(name: "  ", items: [.init(name: "X\nY", muscle: .dos, equipment: .autre, kind: .weight, sets: 900, repMin: -3, repMax: -9, rest: 99_999, superset: "Z")])
        let clean = SharedRoutine(code: wild.code)
        #expect(clean?.name == "Séance partagée")
        #expect(clean?.items.first?.name == "X Y")
        #expect(clean?.items.first?.sets == 10)
        #expect(clean?.items.first?.repMin == 1)
        #expect(clean?.items.first?.repMax == 1)
        #expect(clean?.items.first?.rest == 600)
        #expect(clean?.items.first?.superset == nil)
    }
}

@Suite struct ExerciseTrendTests {
    private let day = Date(timeIntervalSince1970: 1_800_000_000)
    private func made(_ days: Double, _ weight: Double?, _ reps: Int, _ type: SetType = .normal) -> DatedSet {
        DatedSet(date: day.addingTimeInterval(days * 86_400), weight: weight, reps: reps, type: type)
    }

    @Test func oneValuePerDay() {
        let sets = [made(7, 85, 5), made(0, 40, 10, .warmup), made(0, 80, 8), made(0, 82.5, 5)]
        #expect(ExerciseTrend.points(sets, measure: .weight, kind: .weight).map(\.value) == [82.5, 85])
        #expect(ExerciseTrend.points(sets, measure: .volume, kind: .weight).map(\.value) == [80 * 8 + 82.5 * 5, 425])
        #expect(ExerciseTrend.points(sets, measure: .reps, kind: .weight).map(\.value) == [8, 5])
    }

    @Test func assistanceGoesDown() {
        let sets = [made(0, 30, 8), made(0, 20, 5), made(7, 0, 5)]
        #expect(ExerciseTrend.points(sets, measure: .weight, kind: .assisted).map(\.value) == [20, 0])
    }

    @Test func nothingLoggedGivesNoPoint() {
        let sets = [made(0, nil, 12), made(7, nil, 14)]
        #expect(ExerciseTrend.points(sets, measure: .e1rm, kind: .bodyweight).isEmpty)
        #expect(ExerciseTrend.points(sets, measure: .volume, kind: .bodyweight).isEmpty)
        #expect(ExerciseTrend.points(sets, measure: .reps, kind: .bodyweight).map(\.value) == [12, 14])
    }
}
