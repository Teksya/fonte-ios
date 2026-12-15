import SwiftUI
import FonteKit

/// Premier lancement : le profil (pour la nutrition), Apple Santé, puis un programme tout fait ou partir de zéro.
struct OnboardingView: View {
    @Environment(HealthService.self) private var health
    var done: () -> Void
    @State private var step = 0
    @State private var profile = ProfileStore.load()
    @State private var selected: Program.ID? = Program.all.first?.id

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case 0: welcome
                case 1: ProfileForm(profile: $profile)
                default: programs
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    if step == 1 { ProfileStore.save(profile) }
                    if step < 2 { withAnimation { step += 1 } } else { finish() }
                } label: {
                    Text(step < 2 ? "Continuer" : "C'est parti").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .glassButton(prominent: true)
                .tint(.fonte)
                .padding()
            }
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Image(systemName: "figure.strengthtraining.traditional").font(.system(size: 56, weight: .semibold)).foregroundStyle(Color.fonte.gradient)
            Text("Bienvenue sur Fonte").font(.largeTitle.bold())
            Text("Ton carnet de muscu : tes séances série par série, le repos qui se compte tout seul (aussi sur ta montre), tes progrès, ta nutrition.")
                .foregroundStyle(.secondary)
            Button {
                Task { await health.requestAuthorization() }
            } label: {
                Label(health.isAuthorized ? "Apple Santé connecté" : "Connecter Apple Santé", systemImage: "heart.fill")
            }
            .glassButton()
            .tint(.pink)
            .disabled(health.isAuthorized)
            if let error = health.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.red)
            }
            Text("Fréquence cardiaque de ta montre, pas, poids, et tes séances enregistrées dans Santé.")
                .font(.footnote).foregroundStyle(.secondary)
            Spacer()
        }
        .padding()
    }

    private var programs: some View {
        List {
            Section {
                Text("Choisis un programme pour commencer. Tu pourras le modifier, ou en créer un à toi, quand tu veux.")
                    .foregroundStyle(.secondary)
            }
            Section("Programmes") {
                ForEach(Program.all) { program in
                    Button { selected = program.id } label: {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(program.title).font(.headline)
                                Text(program.summary).font(.subheadline).foregroundStyle(.secondary)
                                Text(program.routines.map(\.name).joined(separator: " · ")).font(.caption).foregroundStyle(.fonte)
                            }
                            Spacer()
                            check(selected == program.id)
                        }
                    }
                    .tint(.primary)
                }
                Button { selected = nil } label: {
                    HStack { Text("Je pars de zéro").font(.headline); Spacer(); check(selected == nil) }
                }
                .tint(.primary)
            }
        }
        .navigationTitle("Ton programme")
    }

    private func check(_ on: Bool) -> some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Color.fonte : Color.secondary).font(.title3)
    }

    private func finish() {
        if let program = Program.all.first(where: { $0.id == selected }) { attempt { try WorkoutService().install(program) } }
        done()
    }
}
