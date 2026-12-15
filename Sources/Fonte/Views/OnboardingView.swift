import SwiftUI
import SwiftData
import FonteKit

/// Premier lancement : choisir un programme tout fait, ou partir de zéro.
struct OnboardingView: View {
    @Environment(\.modelContext) private var context
    var done: () -> Void
    @State private var selected: Program.ID? = Program.all.first?.id

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: "circle.circle.fill").font(.system(size: 44)).foregroundStyle(.orange)
                        Text("Bienvenue sur Fonte").font(.largeTitle.bold())
                        Text("Choisis un programme pour commencer. Tu pourras le modifier, ou en créer un à toi, quand tu veux.")
                            .foregroundStyle(.secondary)
                    }
                    .listRowBackground(Color.clear)
                }
                Section("Programmes") {
                    ForEach(Program.all) { program in
                        Button { selected = program.id } label: {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(program.title).font(.headline)
                                    Text(program.summary).font(.subheadline).foregroundStyle(.secondary)
                                    Text(program.routines.map(\.name).joined(separator: " · ")).font(.caption).foregroundStyle(.orange)
                                }
                                Spacer()
                                Image(systemName: selected == program.id ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected == program.id ? .orange : .secondary)
                                    .font(.title3)
                            }
                        }
                        .tint(.primary)
                    }
                    Button { selected = nil } label: {
                        HStack {
                            Text("Je pars de zéro").font(.headline)
                            Spacer()
                            Image(systemName: selected == nil ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected == nil ? .orange : .secondary).font(.title3)
                        }
                    }
                    .tint(.primary)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    if let program = Program.all.first(where: { $0.id == selected }) { Seeder.install(program, in: context) }
                    done()
                } label: {
                    Text("C'est parti").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .padding()
            }
        }
    }
}
