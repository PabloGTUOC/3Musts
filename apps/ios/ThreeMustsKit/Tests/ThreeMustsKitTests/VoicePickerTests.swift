import XCTest
import AVFoundation
@testable import ThreeMustsCore

final class VoicePickerTests: XCTestCase {
    func testNoveltyAndRoboticVoicesAreExcluded() {
        XCTAssertFalse(VoicePicker.isNatural(identifier: "com.apple.speech.synthesis.voice.BadNews", isNovelty: false))
        XCTAssertFalse(VoicePicker.isNatural(identifier: "com.apple.eloquence.en-US.Grandpa", isNovelty: false))
        XCTAssertFalse(VoicePicker.isNatural(identifier: "com.apple.voice.compact.en-US.Whisper", isNovelty: true))
        XCTAssertTrue(VoicePicker.isNatural(identifier: "com.apple.voice.compact.en-US.Samantha", isNovelty: false))
    }

    func testPickedVoiceIsNatural() throws {
        for lang in ["en", "es", "de"] {
            guard let v = VoicePicker.best(for: lang) else { continue }
            print("VOICE \(lang): \(v.name) \(v.identifier) q=\(v.quality.rawValue)")
            XCTAssertFalse(v.voiceTraits.contains(.isNoveltyVoice), v.identifier)
            XCTAssertFalse(v.identifier.lowercased().contains("eloquence"), v.identifier)
        }
    }
}
