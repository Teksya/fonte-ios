// Premier lancement : le catalogue d'exercices, puis le programme choisi à l'accueil.
import Foundation
import SwiftData
import FonteKit

@MainActor
enum Seeder {
    /// Ajoute les exercices du catalogue qui manquent (par nom) : sans effet si tout est déjà là.
    static func ensureCatalog(_ context: ModelContext) {
        let existing = Set(((try? context.fetch(FetchDescriptor<Exercise>())) ?? []).map(\.name))
        for template in Catalog.exercises where !existing.contains(template.name) {
            context.insert(Exercise(template: template))
        }
        try? context.save()
    }

    /// Installe un programme tout fait comme rotation : les séances types déjà là sont archivées.
    static func install(_ program: Program, in context: ModelContext) {
        let exercises = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        let byName = Dictionary(exercises.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        for routine in (try? context.fetch(FetchDescriptor<Routine>(predicate: #Predicate { !$0.isArchived }))) ?? [] {
            routine.isArchived = true
        }
        for (sort, spec) in program.routines.enumerated() {
            let routine = Routine(name: spec.name, sort: sort)
            context.insert(routine)
            for (index, item) in spec.items.enumerated() {
                guard let exercise = byName[item.exercise] else { continue }
                let routineItem = RoutineItem(exercise: exercise, sort: index, sets: item.sets, repMin: item.repMin, repMax: item.repMax, restSeconds: item.rest)
                routineItem.routine = routine
                context.insert(routineItem)
            }
        }
        try? context.save()
    }
}
