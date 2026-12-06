import AVFoundation
import Foundation

/// Offline native macOS text-to-speech pronunciation helper using AVSpeechSynthesizer.
@MainActor
final class PronunciationService {
    private let synthesizer = AVSpeechSynthesizer()

    func speak(_ text: String, languageCode: String) {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        let utterance = AVSpeechUtterance(string: text)
        let locale = localeIdentifier(for: languageCode)
        utterance.voice = AVSpeechSynthesisVoice(language: locale) ?? AVSpeechSynthesisVoice(language: languageCode)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.94
        synthesizer.speak(utterance)
    }

    private func localeIdentifier(for code: String) -> String {
        switch code.lowercased() {
        case "en": return "en-US"
        case "id": return "id-ID"
        case "ms": return "ms-MY"
        case "es": return "es-ES"
        case "fr": return "fr-FR"
        case "de": return "de-DE"
        case "ja": return "ja-JP"
        case "ko": return "ko-KR"
        case "zh": return "zh-CN"
        case "nl": return "nl-NL"
        case "it": return "it-IT"
        case "pt": return "pt-PT"
        case "ar": return "ar-SA"
        case "hi": return "hi-IN"
        case "ru": return "ru-RU"
        default: return code
        }
    }
}
