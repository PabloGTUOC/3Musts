import AVFoundation
import Foundation

/// Picks a natural-sounding speech voice for guided meditation on iPhone and Watch.
///
/// The system voice list also contains novelty voices (Bad News, Whisper, Zarvox…) and the
/// robotic Eloquence voices (Eddy, Grandpa…). Sorting by identifier alone can land on one of
/// those, so they are excluded and well-known natural voices are preferred.
public enum VoicePicker {
    /// Slightly slower than the system default, without pitch shifting.
    public static let calmRate: Float = AVSpeechUtteranceDefaultSpeechRate * 0.9

    static let preferredNames: [String: [String]] = [
        "en": ["Ava", "Zoe", "Samantha", "Allison", "Evan", "Nathan", "Serena", "Karen", "Daniel", "Susan"],
        "es": ["Mónica", "Monica", "Marisol", "Paulina", "Jorge"],
        "de": ["Anna", "Petra", "Helena", "Markus", "Yannick"],
    ]

    static let preferredRegions: [String: String] = ["en": "en-us", "es": "es-es", "de": "de-de"]

    public static func isNatural(identifier: String, isNovelty: Bool) -> Bool {
        let id = identifier.lowercased()
        return !isNovelty
            && !id.contains("eloquence")
            && !id.contains("speech.synthesis.voice") // legacy macOS novelty voices
    }

    public static func best(for languagePrefix: String) -> AVSpeechSynthesisVoice? {
        let prefix = languagePrefix.lowercased()
        let candidates = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.lowercased().hasPrefix(prefix)
                && isNatural(identifier: $0.identifier, isNovelty: $0.voiceTraits.contains(.isNoveltyVoice))
        }
        let locale = Locale.current.identifier.replacingOccurrences(of: "_", with: "-").lowercased()
        let region = locale.hasPrefix(prefix) ? locale : (preferredRegions[prefix] ?? prefix)
        let names = preferredNames[prefix] ?? []

        func score(_ v: AVSpeechSynthesisVoice) -> Int {
            var s = v.quality.rawValue * 100 // premium (3) > enhanced (2) > default (1)
            if v.language.lowercased() == region { s += 20 }
            if let rank = names.firstIndex(where: { v.name.hasPrefix($0) }) { s += 15 - rank }
            return s
        }
        let best = candidates.max { lhs, rhs in
            let (l, r) = (score(lhs), score(rhs))
            return l != r ? l < r : lhs.identifier > rhs.identifier
        }
        return best ?? AVSpeechSynthesisVoice(language: preferredRegions[prefix] ?? prefix)
    }
}
