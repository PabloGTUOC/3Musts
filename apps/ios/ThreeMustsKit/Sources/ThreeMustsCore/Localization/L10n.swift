import Foundation

/// Resolves localized strings for an explicit language (`en`, `es`, `de`) from `.lproj` bundles,
/// independent of the process locale (`Locale.current`).
public enum L10n {
    public static let supportedLanguages = ["en", "es", "de"]

    public static var coreBundle: Bundle { .module }

    public static func normalizedLanguage(_ language: String) -> String {
        let lower = language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.hasPrefix("es") { return "es" }
        if lower.hasPrefix("de") { return "de" }
        return "en"
    }

    public static func locale(for language: String) -> Locale {
        Locale(identifier: normalizedLanguage(language))
    }

    /// Returns the device's preferred language if it is `es` or `de`, otherwise `en`.
    public static func preferredDeviceLanguage(
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> String {
        guard let first = preferredLanguages.first?.lowercased() else {
            return "en"
        }
        if first.hasPrefix("es") { return "es" }
        if first.hasPrefix("de") { return "de" }
        return "en"
    }

    public static func bundle(for language: String, in baseBundle: Bundle? = nil) -> Bundle {
        let resolvedBase = baseBundle ?? .module
        let normalized = normalizedLanguage(language)
        if let path = resolvedBase.path(forResource: normalized, ofType: "lproj"),
           let langBundle = Bundle(path: path) {
            return langBundle
        }
        if normalized != "en",
           let enPath = resolvedBase.path(forResource: "en", ofType: "lproj"),
           let enBundle = Bundle(path: enPath) {
            return enBundle
        }
        return resolvedBase
    }

    public static func string(
        _ key: String,
        language: String = AppGroupConfig.appLanguage,
        in baseBundle: Bundle? = nil
    ) -> String {
        let sentinel = "__THREEMUSTS_MISSING__"
        let langBundle = bundle(for: language, in: baseBundle)
        let localized = langBundle.localizedString(forKey: key, value: sentinel, table: nil)
        if localized != sentinel {
            return localized
        }
        if normalizedLanguage(language) != "en" {
            let enBundle = bundle(for: "en", in: baseBundle)
            let fallback = enBundle.localizedString(forKey: key, value: sentinel, table: nil)
            if fallback != sentinel {
                return fallback
            }
        }
        return key
    }

    public static func format(
        _ key: String,
        language: String = AppGroupConfig.appLanguage,
        in baseBundle: Bundle? = nil,
        _ args: CVarArg...
    ) -> String {
        let template = string(key, language: language, in: baseBundle)
        return String(format: template, locale: locale(for: language), arguments: args)
    }
}
