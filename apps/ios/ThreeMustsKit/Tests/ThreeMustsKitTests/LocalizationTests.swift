import Foundation
import Testing
@testable import ThreeMustsCore
@testable import ThreeMustsKit

private struct XCStringsFile: Decodable {
    let sourceLanguage: String
    let strings: [String: Entry]

    struct Entry: Decodable {
        let shouldTranslate: Bool?
        let localizations: [String: Localization]?
    }

    struct Localization: Decodable {
        let stringUnit: StringUnit?
        let variations: Variations?
        let substitutions: [String: Substitution]?
    }

    struct StringUnit: Decodable {
        let state: String
        let value: String
    }

    struct Variations: Decodable {
        let plural: [String: VariationLeaf]?
    }

    struct VariationLeaf: Decodable {
        let stringUnit: StringUnit?
    }

    struct Substitution: Decodable {
        let variations: Variations?
    }

    static func hasValidTranslation(_ loc: Localization?) -> Bool {
        guard let loc else { return false }

        if let unit = loc.stringUnit {
            guard unit.state == "translated",
                  !unit.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return false
            }
            if let subs = loc.substitutions, !subs.isEmpty {
                for sub in subs.values {
                    guard let plural = sub.variations?.plural,
                          let other = plural["other"]?.stringUnit,
                          other.state == "translated",
                          !other.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        return false
                    }
                }
            }
            return true
        }

        if let plural = loc.variations?.plural, !plural.isEmpty {
            guard let other = plural["other"]?.stringUnit,
                  other.state == "translated",
                  !other.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return false
            }
            for leaf in plural.values {
                guard let unit = leaf.stringUnit,
                      unit.state == "translated",
                      !unit.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    return false
                }
            }
            return true
        }

        return false
    }
}

@Test("Every Localizable.xcstrings key has translated es and de values")
func allStringCatalogsHaveCompleteEsAndDeTranslations() throws {
    // Locate apps/ios relative to this test source file
    let iosRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // ThreeMustsKitTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // ThreeMustsKit
        .deletingLastPathComponent() // apps/ios

    let catalogPaths = [
        "ThreeMustsKit/Sources/ThreeMustsCore/Resources/Localizable.xcstrings",
        "ThreeMusts/Localizable.xcstrings",
        "ThreeMustsWatch/Localizable.xcstrings",
        "ThreeMustsWidgets/Localizable.xcstrings",
        "ThreeMustsWatchWidgets/Localizable.xcstrings"
    ]

    for relPath in catalogPaths {
        let url = iosRoot.appendingPathComponent(relPath)
        #expect(FileManager.default.fileExists(atPath: url.path), "Missing catalog at \(relPath)")
        let data = try Data(contentsOf: url)
        let catalog = try JSONDecoder().decode(XCStringsFile.self, from: data)
        #expect(!catalog.strings.isEmpty, "Empty catalog at \(relPath)")

        for (key, entry) in catalog.strings where entry.shouldTranslate != false {
            let esOk = XCStringsFile.hasValidTranslation(entry.localizations?["es"])
            let deOk = XCStringsFile.hasValidTranslation(entry.localizations?["de"])
            #expect(esOk, "Missing or untranslated 'es' for key '\(key)' in \(relPath)")
            #expect(deOk, "Missing or untranslated 'de' for key '\(key)' in \(relPath)")
        }
    }
}

@Test("L10n resolves explicit language bundles independent of process locale and handles plurals")
func l10nResolvesExplicitLanguageAndPlurals() {
    #expect(L10n.string("Stretch", language: "en") == "Stretch")
    #expect(L10n.string("Stretch", language: "es") == "Estirar")
    #expect(L10n.string("Stretch", language: "de") == "Dehnen")
    // Falls back to English for unsupported language
    #expect(L10n.string("Stretch", language: "fr") == "Stretch")

    #expect(L10n.format("%@ %lld left", language: "es", "Piernas", 1) == "Piernas: falta 1")
    #expect(L10n.format("%@ %lld left", language: "es", "Piernas", 40) == "Piernas: faltan 40")
    #expect(L10n.format("%@ %lld left", language: "de", "Beine", 40) == "Beine: noch 40")

    #expect(L10n.format("Logged +%lld %@ reps (%lld/%lld).", language: "es", 1, "Piernas", 1, 100) == "Registrada +1 rep de Piernas (1/100).")
    #expect(L10n.format("Logged +%lld %@ reps (%lld/%lld).", language: "es", 10, "Piernas", 10, 100) == "Registradas +10 reps de Piernas (10/100).")
}

@Test("Preferred device language picks es/de when primary else en")
func preferredDeviceLanguageDefault() {
    #expect(L10n.preferredDeviceLanguage(preferredLanguages: ["es-ES", "en-US"]) == "es")
    #expect(L10n.preferredDeviceLanguage(preferredLanguages: ["de-DE"]) == "de")
    #expect(L10n.preferredDeviceLanguage(preferredLanguages: ["fr-FR", "es-ES"]) == "en")
    #expect(L10n.preferredDeviceLanguage(preferredLanguages: []) == "en")
}

@Test("Dates, muscles, stretch focus, and nudges localize cleanly in es and de")
func localizedFormatsAndNudges() {
    // 2026-12-24 is Thursday
    let esDate = DateCutoff.formattedHeaderDate(for: "2026-12-24", locale: L10n.locale(for: "es"))
    let deDate = DateCutoff.formattedHeaderDate(for: "2026-12-24", locale: L10n.locale(for: "de"))
    #expect(esDate == "jueves, 24 dic")
    #expect(deDate == "Donnerstag, 24. Dez.")

    #expect(MuscleFormatter.displayName(for: "gluteus_maximus", language: "es") == "Glúteos")
    #expect(MuscleFormatter.displayName(for: "gluteus_maximus", language: "de") == "Gesäß")
    #expect(StretchFocusFormatter.displayName(for: "ribs", language: "es") == "Costillas")
    #expect(StretchFocusFormatter.displayName(for: "ribs", language: "de") == "Rippen")

    let rem = RemainingRepsByBlock(legs: 40, core: 100, upper: 65)
    #expect(NudgeScheduler.repNudgeBody(remaining: rem, language: "es") == "Piernas: faltan 40 · Core: faltan 100 · Tren sup.: faltan 65")
    #expect(NudgeScheduler.repNudgeBody(remaining: rem, language: "de") == "Beine: noch 40 · Rumpf: noch 100 · Oberkörper: noch 65")
}
