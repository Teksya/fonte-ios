import SwiftUI
import AuthenticationServices
import FonteKit

/// Premier lancement : le compte (se connecter, en créer un, ou continuer sans), Apple Santé, le profil (pour la
/// nutrition), puis un programme tout fait ou partir de zéro.
struct OnboardingView: View {
    @Environment(HealthService.self) private var health
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    var done: () -> Void
    @State private var step = 0
    @State private var profile = ProfileStore.load()
    @State private var selected: Program.ID? = Program.all.first?.id
    private var sync = SyncService.shared

    init(done: @escaping () -> Void) { self.done = done }

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case 0: account
                case 1: welcome
                case 2: ProfileForm(profile: $profile)
                default: programs
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    // Compte connecté : ses programmes arrivent avec la synchro, on n'en ajoute pas d'office.
                    if step == 0, sync.isConnected { selected = nil }
                    if step == 2 { ProfileStore.save(profile) }
                    if step < 3 { withAnimation { step += 1 } } else { finish() }
                } label: {
                    Text(step == 0 && !sync.isConnected ? "Continuer sans compte" : step < 3 ? "Continuer" : "C'est parti")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .glassButton(prominent: true)
                .tint(.fonteFill)
                .padding()
            }
            .toolbar {
                if step > 0 {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { withAnimation { step -= 1 } } label: { Label("Retour", systemImage: "chevron.left") }
                    }
                }
            }
        }
    }

    private var account: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Image(systemName: "figure.strengthtraining.traditional").font(.system(size: 56, weight: .semibold)).foregroundStyle(Color.fonte.gradient)
                    Text("Bienvenue sur Fonte").font(.largeTitle.bold())
                    Text("Ton carnet de muscu : tes séances série par série, le repos qui se compte tout seul (aussi sur ta montre), tes progrès, ta nutrition.")
                        .foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
            }
            Section {
                if sync.isConnected {
                    Label("Connecté à \(sync.serverLabel)", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Button {
                        Task { await sync.connect(with: webAuthenticationSession) }
                    } label: {
                        Label("Se connecter ou créer un compte", systemImage: "person.crop.circle.badge.plus")
                    }
                }
                if let error = sync.lastError {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
            } header: {
                Text("Compte Fonte")
            } footer: {
                Text("Avec un compte, tes données sont sauvegardées, les mêmes sur le site et sur l'iPhone, et tu as le coach IA. Sans compte, tout reste sur ce téléphone : tu pourras te connecter plus tard dans Plus › Compte Fonte.")
            }
            if !sync.isConnected {
                Section {
                    DisclosureGroup("Autre serveur") { ServerField() }
                } footer: {
                    Text("Si tu héberges ton propre Fonte, mets son adresse avant de te connecter.")
                }
            }
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Image(systemName: "heart.fill").font(.system(size: 56, weight: .semibold)).foregroundStyle(Color.pink.gradient)
            Text("Apple Santé").font(.largeTitle.bold())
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
                Text(sync.isConnected
                     ? "Tes programmes du site arrivent avec la synchro. Tu peux aussi ajouter un programme tout fait."
                     : "Choisis un programme pour commencer. Tu pourras le modifier, ou en créer un à toi, quand tu veux.")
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
                                ProgramCycleLabel(program: program)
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
        if let program = Program.all.first(where: { $0.id == selected }) {
            attempt {
                try WorkoutService().install(program)
                DeloadPlan.adopt(program, replacing: true)
            }
        }
        done()
    }
}
