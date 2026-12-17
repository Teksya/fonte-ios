import Foundation
import Speech
import AVFoundation
import Observation

/// « Dicter la série » : la reconnaissance vocale d'iOS en français, une phrase à la fois.
/// La phrase est lue par `SpokenSet.parse` (FonteKit), comme sur le site.
@MainActor
@Observable
final class VoiceDictation {
    private(set) var isListening = false
    private(set) var heard = ""
    var error: String?

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var done: ((String) -> Void)?
    @ObservationIgnored private var delivered = false
    /// Le dernier mot entendu : après un silence, l'écoute s'arrête d'elle-même (voir `stopAfterSilence`).
    @ObservationIgnored private var lastHeard = Date.now
    /// Arrêter l'écoute après ce silence (en secondes) une fois qu'on a parlé ; nil : seulement au bout du temps prévu.
    var stopAfterSilence: Double?

    /// Une écoute : elle s'arrête seule après `maxSeconds`, ou quand on touche à nouveau.
    func toggle(maxSeconds: Double = 8, _ onText: @escaping (String) -> Void) {
        if isListening { finish(); return }
        Task { await start(maxSeconds: maxSeconds, onText) }
    }

    private func start(maxSeconds: Double, _ onText: @escaping (String) -> Void) async {
        error = nil
        heard = ""
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard speech == .authorized else { error = "Dictée refusée : autorise-la dans Réglages, Fonte."; return }
        guard await AVAudioApplication.requestRecordPermission() else { error = "Micro refusé : autorise-le dans Réglages, Fonte."; return }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "fr-FR")), recognizer.isAvailable else {
            error = "Dictée indisponible pour le moment."
            return
        }

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true)
        } catch {
            self.error = "Micro indisponible."
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
            request.append(buffer)
        }
        engine.prepare()
        do { try engine.start() } catch {
            self.error = "Micro indisponible."
            restoreAudio()
            return
        }
        self.engine = engine
        self.request = request
        self.done = onText
        delivered = false
        isListening = true
        lastHeard = .now
        if let silence = stopAfterSilence {
            Task { [weak self] in
                while let self, self.isListening {
                    try? await Task.sleep(for: .milliseconds(300))
                    if !self.heard.isEmpty, Date.now.timeIntervalSince(self.lastHeard) > silence { self.finish() }
                }
            }
        }

        task = recognizer.recognitionTask(with: request) { [weak self] result, failure in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            Task { @MainActor in
                guard let self else { return }
                if let text, text != self.heard {
                    self.heard = text
                    self.lastHeard = .now
                }
                if isFinal { self.deliver() }
                else if failure != nil {
                    if self.heard.isEmpty { self.error = "Rien entendu, recommence." }
                    self.deliver()
                }
            }
        }
        // On s'arrête seul au bout du temps prévu.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(maxSeconds))
            if self?.isListening == true { self?.finish() }
        }
    }

    /// Fin de l'écoute : la reconnaissance rend son dernier résultat.
    func finish() {
        guard isListening else { return }
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        isListening = false
        // Si la reconnaissance ne rend rien de final, on prend ce qu'elle a entendu.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            self?.deliver()
        }
    }

    private func deliver() {
        guard !delivered else { return }
        delivered = true
        if isListening {
            engine?.stop()
            engine?.inputNode.removeTap(onBus: 0)
            request?.endAudio()
            isListening = false
        }
        task?.cancel()
        task = nil
        request = nil
        engine = nil
        restoreAudio()
        let text = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, error == nil { done?(String(text.prefix(4000))) }
        done = nil
    }

    /// Remet le son de la séance (bips de repos) comme avant.
    private func restoreAudio() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        if RestTimer.shared.isRunning {
            RestSound.hold()
        } else {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
