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
}
