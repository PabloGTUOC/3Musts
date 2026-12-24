import Foundation

/// The three daily pillars tracked by 3Musts.
public enum Must: String, Codable, CaseIterable, Sendable {
    case stretch
    case meditate
    case move

    public var displayName: String {
        displayName(language: AppGroupConfig.appLanguage)
    }

    public func displayName(language: String) -> String {
        switch self {
        case .stretch: return L10n.string("Stretch", language: language)
        case .meditate: return L10n.string("Meditate", language: language)
        case .move: return L10n.string("Move", language: language)
        }
    }
}

/// The three movement exercise blocks tracked each day.
public enum Block: String, Codable, CaseIterable, Sendable {
    case legs
    case core
    case upper

    public var displayName: String {
        displayName(language: AppGroupConfig.appLanguage)
    }

    public func displayName(language: String) -> String {
        switch self {
        case .legs: return L10n.string("Legs", language: language)
        case .core: return L10n.string("Core", language: language)
        case .upper: return L10n.string("Upper", language: language)
        }
    }
}

/// Sync state for locally created or deleted events.
public enum SyncState: String, Codable, Sendable {
    case pending
    case synced
    case rejected
}

/// Supported meditation main practices.
public enum MeditationPracticeKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case breathObservation = "breath_observation"
    case bodyScan = "body_scan"
    case breathCounting = "breath_counting"
    case lovingKindness = "loving_kindness"
    case focusReset = "focus_reset"

    public var id: String { rawValue }

    public var displayName: String {
        displayName(language: AppGroupConfig.appLanguage)
    }

    public func displayName(language: String) -> String {
        switch self {
        case .breathObservation: return L10n.string("Breath observation", language: language)
        case .bodyScan: return L10n.string("Body scan", language: language)
        case .breathCounting: return L10n.string("Breath counting", language: language)
        case .lovingKindness: return L10n.string("Loving-kindness", language: language)
        case .focusReset: return L10n.string("Focus reset", language: language)
        }
    }

    public var subtitle: String {
        subtitle(language: AppGroupConfig.appLanguage)
    }

    public func subtitle(language: String) -> String {
        switch self {
        case .breathObservation: return L10n.string("Notice each breath at the nostrils or belly", language: language)
        case .bodyScan: return L10n.string("Move attention steadily from your feet to your face", language: language)
        case .breathCounting: return L10n.string("Count each out-breath lightly from 1 to 10", language: language)
        case .lovingKindness: return L10n.string("Offer warm wishes to yourself and outward to everyone", language: language)
        case .focusReset: return L10n.string("Land, name what is on your mind, and return clearly", language: language)
        }
    }

    public var symbolName: String {
        switch self {
        case .breathObservation: return "wind"
        case .bodyScan: return "figure.stand"
        case .breathCounting: return "number.circle"
        case .lovingKindness: return "heart.fill"
        case .focusReset: return "scope"
        }
    }
}

/// Supported meditation breathing openers.
public enum MeditationOpenerKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case box = "box"
    case fourSevenEight = "4-7-8"

    public var id: String { rawValue }

    public var shortLabel: String {
        shortLabel(language: AppGroupConfig.appLanguage)
    }

    public func shortLabel(language: String) -> String {
        switch self {
        case .box: return L10n.string("Box (4-4-4-4)", language: language)
        case .fourSevenEight: return L10n.string("4-7-8", language: language)
        }
    }

    public func label(breathHolds: Bool, language: String = AppGroupConfig.appLanguage) -> String {
        if breathHolds {
            return shortLabel(language: language)
        }
        switch self {
        case .box: return L10n.string("Steady (4-4)", language: language)
        case .fourSevenEight: return L10n.string("Long exhale (4-8)", language: language)
        }
    }
}
