import Foundation

/// The three daily pillars tracked by 3Musts.
public enum Must: String, Codable, CaseIterable, Sendable {
    case stretch
    case meditate
    case move
}

/// The three movement exercise blocks tracked each day.
public enum Block: String, Codable, CaseIterable, Sendable {
    case legs
    case core
    case upper

    public var displayName: String {
        switch self {
        case .legs: return "Legs"
        case .core: return "Core"
        case .upper: return "Upper"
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
        switch self {
        case .breathObservation: return "Breath observation"
        case .bodyScan: return "Body scan"
        case .breathCounting: return "Breath counting"
        case .lovingKindness: return "Loving-kindness"
        case .focusReset: return "Focus reset"
        }
    }

    public var subtitle: String {
        switch self {
        case .breathObservation: return "Notice each breath at the nostrils or belly"
        case .bodyScan: return "Move attention steadily from your feet to your face"
        case .breathCounting: return "Count each out-breath lightly from 1 to 10"
        case .lovingKindness: return "Offer warm wishes to yourself and outward to everyone"
        case .focusReset: return "Land, name what is on your mind, and return clearly"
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
        switch self {
        case .box: return "Box (4-4-4-4)"
        case .fourSevenEight: return "4-7-8"
        }
    }

    public func label(breathHolds: Bool) -> String {
        if breathHolds {
            return shortLabel
        }
        switch self {
        case .box: return "Steady (4-4)"
        case .fourSevenEight: return "Long exhale (4-8)"
        }
    }
}
