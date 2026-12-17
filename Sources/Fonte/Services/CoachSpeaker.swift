import Foundation
import AVFoundation
import Observation

/// Lit à voix haute les réponses du coach (voix française d'iOS), quand la question a été posée à la voix.
@MainActor
@Observable
final class CoachSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var isSpeaking = false
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ markdown: String) {
        stop()
        let text = Self.plain(markdown)
        guard !text.isEmpty else { return }
        // Par-dessus la musique, en la baissant le temps de la réponse.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "fr-FR")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.05
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    func stop() {
        guard synthesizer.isSpeaking else { return }
        synthesizer.stopSpeaking(at: .immediate)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finished() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finished() }
    }

    private func finished() {
        isSpeaking = false
        // On rend le son à la musique, sauf pendant un repos (les bips en ont besoin).
        if RestTimer.shared.isRunning {
            RestSound.hold()
        } else {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    /// Le Markdown du coach sans ses marques (gras, titres, puces, liens), pour une lecture naturelle.
    static func plain(_ markdown: String) -> String {
        var text = markdown
        for (pattern, template) in [
            (#"\[([^\]]+)\]\([^)]+\)"#, "$1"),
            (#"(?m)^\s*#{1,6}\s*"#, ""),
            (#"(?m)^\s*[-*•]\s+"#, ""),
            (#"\*\*|__|\*|`"#, ""),
        ] {
            text = text.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
