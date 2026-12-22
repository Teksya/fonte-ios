import SwiftUI

/// Le coach IA, comme la page Coach du site : la conversation, ce qu'il a fait, les actions à confirmer,
/// « Ce qu'il sait de toi » et « Nouvelle conversation ». Il lit tes séances synchronisées avec ton compte.
struct CoachView: View {
    @State private var messages: [CoachMessage] = []
    @State private var profile: String?
    @State private var suggestions: [String] = CoachView.fallbackSuggestions
    @State private var draft = ""
    @State private var loading = true
    @State private var thinking = false
    /// Ton message, affiché tout de suite, le temps que le coach réponde.
    @State private var pending: String?
    @State private var error: String?
    @State private var showProfile = false
    @State private var confirmReset = false
    @State private var reporting: CoachMessage?
    @State private var dictation = VoiceDictation()
    @FocusState private var focused: Bool

    private var sync: SyncService { SyncService.shared }

    var body: some View {
        Group {
            if !sync.isConnected {
                ContentUnavailableView {
                    Label("Connecte ton compte", systemImage: "person.crop.circle.badge.questionmark")
                } description: {
                    Text("Le coach tourne sur le serveur Fonte et lit tes séances synchronisées.")
                } actions: {
                    NavigationLink("Compte Fonte") { AccountView() }.glassButton(prominent: true).tint(.fonteFill)
                }
            } else {
                conversation
            }
        }
        .navigationTitle("Coach IA")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Button { showProfile = true } label: { Label("Ce qu'il sait de toi", systemImage: "person.text.rectangle") }
                Button(role: .destructive) { confirmReset = true } label: { Label("Nouvelle conversation", systemImage: "square.and.pencil") }
                NavigationLink { AISettingsView() } label: { Label("Réglages de l'IA", systemImage: "gearshape") }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("Options du coach")
            .disabled(!sync.isConnected)
        }
        .onDisappear { dictation.finish() }
        .sheet(item: $reporting) { message in
            ReportCoachMessageView(message: message) {
                if let index = messages.firstIndex(where: { $0.id == message.id }) { messages[index].reported = true }
            }
        }
        .sheet(isPresented: $showProfile) {
            NavigationStack {
                ScrollView {
                    Text(profile?.isEmpty == false ? profile! : "Le coach n'a encore rien noté sur toi. Il retient ce que tu lui dis d'important : objectifs, blessures, préférences.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle("Ce qu'il sait de toi")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("OK") { showProfile = false } }
            }
            .presentationDetents([.medium, .large])
        }
        .confirmationDialog("Repartir de zéro ?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Nouvelle conversation", role: .destructive) { Task { await reset() } }
        } message: {
            Text("La conversation est effacée. Ce qu'il sait de toi est gardé.")
        }
        .task { if sync.isConnected { await load() } }
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if loading {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                    } else if messages.isEmpty, pending == nil {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Pose ta question").font(.headline)
                            Text("Ton programme, une douleur, une stagnation, ce que tu manges : le coach connaît tes séances, tes records et ta nutrition. Il peut aussi adapter tes séances types, avec ta confirmation.")
                                .foregroundStyle(.secondary)
                            ForEach(suggestions, id: \.self) { suggestion in
                                Button(suggestion) { draft = suggestion; focused = true }
                                    .glassButton()
                                    .font(.subheadline)
                            }
                        }
                        .padding()
                        .cardBackground()
                    }
                    ForEach(messages) { message in
                        MessageBubble(message: message) { action, confirm in
                            Task { await decide(action, confirm: confirm) }
                        }
                        .contextMenu {
                            if !message.isUser, message.reported != true {
                                Button { reporting = message } label: { Label("Signaler cette réponse", systemImage: "flag") }
                            }
                        }
                        .id(message.id)
                    }
                    if let pending {
                        Text(pending)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .foregroundStyle(.white)
                            .background(Color.fonteFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .padding(.leading, 40)
                    }
                    if thinking {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Le coach réfléchit…").foregroundStyle(.secondary)
                        }
                        .id("thinking")
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.footnote)
                            .id("error")
                    }
                }
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: messages.count) { _, _ in scrollDown(proxy) }
            .onChange(of: thinking) { _, _ in scrollDown(proxy) }
            .safeAreaInset(edge: .bottom) { inputBar }
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(dictation.isListening ? "Je t'écoute…" : "Écris ou parle au coach", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .focused($focused)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .glassBackground(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            Button { talk() } label: {
                Image(systemName: dictation.isListening ? "stop.fill" : "mic.fill")
                    .font(.headline).padding(10)
                    .symbolEffect(.pulse, isActive: dictation.isListening)
            }
            .glassButton(prominent: dictation.isListening)
            .tint(dictation.isListening ? .red : .fonte)
            .buttonBorderShape(.circle)
            .disabled(thinking)
            .accessibilityLabel(dictation.isListening ? "Arrêter" : "Parler au coach")
            Button {
                Task { await send() }
            } label: {
                Image(systemName: "arrow.up").font(.headline).padding(10)
            }
            .glassButton(prominent: true)
            .tint(.fonteFill)
            .buttonBorderShape(.circle)
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || thinking)
            .accessibilityLabel("Envoyer")
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .overlay(alignment: .top) {
            if let error = dictation.error {
                Text(error).font(.caption).foregroundStyle(.red).offset(y: -18)
            }
        }
        .onChange(of: dictation.heard) { _, heard in
            if dictation.isListening { draft = heard }
        }
    }

    /// Le micro : ce que tu dis s'écrit dans le champ et part au coach dès que tu te tais.
    private func talk() {
        focused = false
        dictation.stopAfterSilence = 1.8
        dictation.toggle(maxSeconds: 60) { text in
            draft = text
            Task { await send() }
        }
    }

    private func scrollDown(_ proxy: ScrollViewProxy) {
        withAnimation {
            if thinking { proxy.scrollTo("thinking", anchor: .bottom) } else if let last = messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
        }
    }

    private func load() async {
        defer { loading = false }
        do {
            let state: CoachState = try await FonteAPI.get("coach")
            messages = state.messages
            profile = state.profile
            if let list = state.suggestions, !list.isEmpty { suggestions = list }
            error = state.enabled == false ? "L'IA est coupée ou pas encore accordée à ton compte. Va dans Réglages de l'IA." : nil
            // La question préparée à l'inscription sur le site part tout de suite, comme sur le site.
            if let first = state.firstAsk, !first.isEmpty, state.enabled != false {
                draft = first
                loading = false
                await send()
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        // Avant toute attente : un second appui pendant la synchro n'envoie pas le message deux fois.
        guard !text.isEmpty, !thinking else { return }
        thinking = true
        pending = text
        draft = ""
        focused = false
        error = nil
        var sent = false
        defer { thinking = false; pending = nil }
        // Les séances du téléphone d'abord : le coach doit voir la dernière.
        await sync.syncIfConnected()
        do {
            struct Body: Encodable { let message: String }
            let _: CoachReply = try await FonteAPI.send("POST", "coach", body: Body(message: text))
            sent = true
            let state: CoachState = try await FonteAPI.get("coach")
            messages = state.messages
            profile = state.profile
        } catch {
            if !sent { draft = text }
            self.error = error.localizedDescription
        }
    }

    private func decide(_ action: CoachAction, confirm: Bool) async {
        error = nil
        do {
            let reply: CoachReply = try await FonteAPI.send("POST", "coach/actions/\(action.id)/\(confirm ? "confirm" : "cancel")")
            let state: CoachState = try await FonteAPI.get("coach")
            messages = state.messages
            if let message = reply.message, !message.isEmpty, reply.ok == false { error = message }
            // Une action confirmée change les séances types ou l'historique sur le site : on les récupère.
            if confirm { await sync.syncIfConnected() }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func reset() async {
        do {
            struct OK: Decodable { let ok: Bool? }
            let _: OK = try await FonteAPI.send("POST", "coach/reset")
            messages = []
        } catch {
            self.error = error.localizedDescription
        }
    }

    private static let fallbackSuggestions = [
        "Mon développé couché stagne, que faire ?",
        "Fais-moi le bilan de ma semaine.",
        "J'ai mal à l'épaule, adapte ma prochaine séance.",
    ]
}

private struct MessageBubble: View {
    let message: CoachMessage
    var decide: (CoachAction, Bool) -> Void

    var body: some View {
        VStack(alignment: message.isUser ? .trailing : .leading, spacing: 6) {
            Text(LocalizedStringKey(message.text))
                .textSelection(.enabled)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .foregroundStyle(message.isUser ? Color.white : Color.primary)
                .background(message.isUser ? Color.fonteFill : Color(.secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            if message.reported == true {
                Label("Signalée", systemImage: "flag.fill").font(.caption).foregroundStyle(.secondary)
            }
            if let did = message.did, !did.isEmpty {
                ForEach(did, id: \.self) { item in
                    Label(item, systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
                }
            }
            ForEach(message.actions ?? []) { action in
                VStack(alignment: .leading, spacing: 8) {
                    Text(action.label).font(.subheadline.weight(.semibold))
                    if let summary = action.summary, !summary.isEmpty { Text(summary).font(.caption).foregroundStyle(.secondary) }
                    if action.isPending {
                        HStack {
                            Button(action.confirmLabel ?? "Confirmer", role: action.danger == true ? .destructive : nil) { decide(action, true) }
                                .glassButton(prominent: true)
                                .tint(action.danger == true ? .red : .fonteFill)
                            Button("Annuler", role: .cancel) { decide(action, false) }.glassButton()
                        }
                        .font(.subheadline)
                    } else {
                        Label(action.result ?? (action.status == "done" ? "Fait" : "Annulé"),
                              systemImage: action.status == "done" ? "checkmark.circle" : "xmark.circle")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardBackground(cornerRadius: 16)
            }
        }
        .frame(maxWidth: .infinity, alignment: message.isUser ? .trailing : .leading)
        .padding(message.isUser ? .leading : .trailing, 40)
    }
}


/// Signaler une réponse du coach (contenu choquant, faux, dangereux) : l'équipe de Fonte la relit.
private struct ReportCoachMessageView: View {
    @Environment(\.dismiss) private var dismiss
    let message: CoachMessage
    var onSent: () -> Void = {}
    @State private var reason = "dangereux"
    @State private var text = ""
    @State private var sending = false
    @State private var sent = false
    @State private var error: String?

    private static let reasons = [
        ("dangereux", "Conseil dangereux ou faux"),
        ("choquant", "Propos choquants ou déplacés"),
        ("autre", "Autre"),
    ]

    var body: some View {
        NavigationStack {
            Form {
                if sent {
                    Section {
                        Label("Merci, la réponse est signalée. L'équipe la relit sous 24 heures.", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                } else {
                    Section {
                        Text(LocalizedStringKey(message.text)).font(.footnote).foregroundStyle(.secondary).lineLimit(6)
                    } header: {
                        Text("La réponse")
                    }
                    Section("Pourquoi") {
                        Picker("Raison", selection: $reason) {
                            ForEach(Self.reasons, id: \.0) { Text($0.1).tag($0.0) }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                        TextField("Précise si tu veux (facultatif)", text: $text, axis: .vertical)
                            .lineLimit(2...6)
                    }
                    if let error { Section { Text(error).foregroundStyle(.red).font(.footnote) } }
                }
            }
            .navigationTitle("Signaler")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(sent ? "Fermer" : "Annuler") { dismiss() } }
                if !sent {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Envoyer") { Task { await send() } }.disabled(sending)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func send() async {
        sending = true
        defer { sending = false }
        struct Body: Encodable { let reason: String; let text: String? }
        struct Reply: Decodable { let ok: Bool? }
        do {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let _: Reply = try await FonteAPI.send("POST", "coach/messages/\(message.id.value)/report",
                                                   body: Body(reason: reason, text: trimmed.isEmpty ? nil : String(trimmed.prefix(500))))
            sent = true
            error = nil
            onSent()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
