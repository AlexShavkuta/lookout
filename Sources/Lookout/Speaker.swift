import AVFoundation

/// Speaks alerts with the best installed system voice. Local, free, ~instant to start.
/// Kokoro / ElevenLabs can replace this later behind the same interface.
@MainActor
final class Speaker {
    private let synth = AVSpeechSynthesizer()
    private lazy var voice: AVSpeechSynthesisVoice? = Self.bestVoice()

    func say(_ text: String) {
        guard !text.isEmpty else { return }
        // A newer alert replaces one still being spoken rather than queueing behind it.
        if synth.isSpeaking { synth.stopSpeaking(at: .word) }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.05
        synth.speak(utterance)
    }

    func stop() { synth.stopSpeaking(at: .immediate) }

    /// Prefers premium, then enhanced quality English voices the user has downloaded.
    private static func bestVoice() -> AVSpeechSynthesisVoice? {
        let english = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }
        let preferredLanguage = Locale.preferredLanguages.first ?? "en-US"
        func rank(_ v: AVSpeechSynthesisVoice) -> Int {
            var score = 0
            switch v.quality {
            case .premium: score += 100
            case .enhanced: score += 50
            default: break
            }
            if v.language == preferredLanguage { score += 10 }
            if v.voiceTraits.contains(.isNoveltyVoice) { score -= 1000 }
            return score
        }
        return english.max { rank($0) < rank($1) } ?? AVSpeechSynthesisVoice(language: "en-US")
    }
}
