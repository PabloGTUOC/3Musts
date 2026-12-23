import Foundation
import SwiftData

// MARK: - SwiftData Persistent Models

@Model
public final class RepEntryRecord {
    @Attribute(.unique) public var id: UUID
    public var localDate: String
    public var timezone: String
    public var blockRaw: String
    public var exerciseId: String
    public var reps: Int
    public var occurredAt: Date
    public var device: String
    public var deletedAt: Date?
    public var syncStateRaw: String
    public var deleteSyncStateRaw: String?
    public var rejectReason: String?
    public var seq: Int?

    public init(
        id: UUID = UUID(),
        localDate: String,
        timezone: String,
        block: Block,
        exerciseId: String,
        reps: Int,
        occurredAt: Date = Date(),
        device: String = "iphone",
        deletedAt: Date? = nil,
        syncState: SyncState = .pending,
        deleteSyncState: SyncState? = nil,
        rejectReason: String? = nil,
        seq: Int? = nil
    ) {
        self.id = id
        self.localDate = localDate
        self.timezone = timezone
        self.blockRaw = block.rawValue
        self.exerciseId = exerciseId
        self.reps = reps
        self.occurredAt = occurredAt
        self.device = device
        self.deletedAt = deletedAt
        self.syncStateRaw = syncState.rawValue
        self.deleteSyncStateRaw = deleteSyncState?.rawValue
        self.rejectReason = rejectReason
        self.seq = seq
    }

    public var block: Block {
        Block(rawValue: blockRaw) ?? .legs
    }

    public var syncState: SyncState {
        get { SyncState(rawValue: syncStateRaw) ?? .pending }
        set { syncStateRaw = newValue.rawValue }
    }

    public var deleteSyncState: SyncState? {
        get { deleteSyncStateRaw.flatMap(SyncState.init(rawValue:)) }
        set { deleteSyncStateRaw = newValue?.rawValue }
    }
}

@Model
public final class StretchSessionRecord {
    @Attribute(.unique) public var id: UUID
    public var localDate: String
    public var timezone: String
    public var setName: String
    public var activeSeconds: Int
    public var startedAt: Date
    public var endedAt: Date
    public var occurredAt: Date
    public var device: String
    public var deletedAt: Date?
    public var syncStateRaw: String
    public var deleteSyncStateRaw: String?
    public var rejectReason: String?
    public var seq: Int?

    public init(
        id: UUID = UUID(),
        localDate: String,
        timezone: String,
        setName: String,
        activeSeconds: Int,
        startedAt: Date,
        endedAt: Date,
        occurredAt: Date? = nil,
        device: String = "iphone",
        deletedAt: Date? = nil,
        syncState: SyncState = .pending,
        deleteSyncState: SyncState? = nil,
        rejectReason: String? = nil,
        seq: Int? = nil
    ) {
        self.id = id
        self.localDate = localDate
        self.timezone = timezone
        self.setName = setName
        self.activeSeconds = activeSeconds
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.occurredAt = occurredAt ?? endedAt
        self.device = device
        self.deletedAt = deletedAt
        self.syncStateRaw = syncState.rawValue
        self.deleteSyncStateRaw = deleteSyncState?.rawValue
        self.rejectReason = rejectReason
        self.seq = seq
    }

    public var syncState: SyncState {
        get { SyncState(rawValue: syncStateRaw) ?? .pending }
        set { syncStateRaw = newValue.rawValue }
    }

    public var deleteSyncState: SyncState? {
        get { deleteSyncStateRaw.flatMap(SyncState.init(rawValue:)) }
        set { deleteSyncStateRaw = newValue?.rawValue }
    }
}

@Model
public final class MeditationSessionRecord {
    @Attribute(.unique) public var id: UUID
    public var localDate: String
    public var timezone: String
    public var practiceRaw: String
    public var seconds: Int
    public var startedAt: Date
    public var endedAt: Date
    public var occurredAt: Date
    public var device: String
    public var deletedAt: Date?
    public var syncStateRaw: String
    public var deleteSyncStateRaw: String?
    public var rejectReason: String?
    public var seq: Int?

    public init(
        id: UUID = UUID(),
        localDate: String,
        timezone: String,
        practice: MeditationPracticeKind,
        seconds: Int,
        startedAt: Date,
        endedAt: Date,
        occurredAt: Date? = nil,
        device: String = "iphone",
        deletedAt: Date? = nil,
        syncState: SyncState = .pending,
        deleteSyncState: SyncState? = nil,
        rejectReason: String? = nil,
        seq: Int? = nil
    ) {
        self.id = id
        self.localDate = localDate
        self.timezone = timezone
        self.practiceRaw = practice.rawValue
        self.seconds = seconds
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.occurredAt = occurredAt ?? endedAt
        self.device = device
        self.deletedAt = deletedAt
        self.syncStateRaw = syncState.rawValue
        self.deleteSyncStateRaw = deleteSyncState?.rawValue
        self.rejectReason = rejectReason
        self.seq = seq
    }

    public var practice: MeditationPracticeKind {
        MeditationPracticeKind(rawValue: practiceRaw) ?? .breathObservation
    }

    public var syncState: SyncState {
        get { SyncState(rawValue: syncStateRaw) ?? .pending }
        set { syncStateRaw = newValue.rawValue }
    }

    public var deleteSyncState: SyncState? {
        get { deleteSyncStateRaw.flatMap(SyncState.init(rawValue:)) }
        set { deleteSyncStateRaw = newValue?.rawValue }
    }
}

@Model
public final class CachedPlanRecord {
    @Attribute(.unique) public var localDate: String
    public var stretchSet: String
    public var legsExerciseId: String
    public var coreExerciseId: String
    public var upperExerciseId: String
    public var stretchTargetSeconds: Int
    public var meditateTargetSeconds: Int
    public var moveTargetReps: Int
    public var legsSwapped: Bool
    public var coreSwapped: Bool
    public var upperSwapped: Bool
    public var updatedAt: Date

    public init(
        localDate: String,
        stretchSet: String,
        legsExerciseId: String,
        coreExerciseId: String,
        upperExerciseId: String,
        stretchTargetSeconds: Int,
        meditateTargetSeconds: Int,
        moveTargetReps: Int,
        legsSwapped: Bool = false,
        coreSwapped: Bool = false,
        upperSwapped: Bool = false,
        updatedAt: Date = Date()
    ) {
        self.localDate = localDate
        self.stretchSet = stretchSet
        self.legsExerciseId = legsExerciseId
        self.coreExerciseId = coreExerciseId
        self.upperExerciseId = upperExerciseId
        self.stretchTargetSeconds = stretchTargetSeconds
        self.meditateTargetSeconds = meditateTargetSeconds
        self.moveTargetReps = moveTargetReps
        self.legsSwapped = legsSwapped
        self.coreSwapped = coreSwapped
        self.upperSwapped = upperSwapped
        self.updatedAt = updatedAt
    }

    public func exerciseId(for block: Block) -> String {
        switch block {
        case .legs: return legsExerciseId
        case .core: return coreExerciseId
        case .upper: return upperExerciseId
        }
    }

    public var targets: DayTargets {
        DayTargets(
            stretchSeconds: stretchTargetSeconds,
            meditateSeconds: meditateTargetSeconds,
            moveReps: moveTargetReps
        )
    }
}

@Model
public final class CatalogueCacheRecord {
    @Attribute(.unique) public var key: String
    public var jsonData: Data
    public var etag: String
    public var updatedAt: Date

    public init(key: String = "default", jsonData: Data, etag: String, updatedAt: Date = Date()) {
        self.key = key
        self.jsonData = jsonData
        self.etag = etag
        self.updatedAt = updatedAt
    }
}

@Model
public final class SyncCursorRecord {
    @Attribute(.unique) public var key: String
    public var cursor: Int
    public var plansUpdatedAtISO: String?
    public var settingsUpdatedAtISO: String?
    public var breathHolds: Bool
    public var language: String
    public var cachedStreakCurrent: Int
    public var cachedStreakBest: Int

    public init(
        key: String = "default",
        cursor: Int = 0,
        plansUpdatedAtISO: String? = nil,
        settingsUpdatedAtISO: String? = nil,
        breathHolds: Bool = true,
        language: String = "en",
        cachedStreakCurrent: Int = 0,
        cachedStreakBest: Int = 0
    ) {
        self.key = key
        self.cursor = cursor
        self.plansUpdatedAtISO = plansUpdatedAtISO
        self.settingsUpdatedAtISO = settingsUpdatedAtISO
        self.breathHolds = breathHolds
        self.language = language
        self.cachedStreakCurrent = cachedStreakCurrent
        self.cachedStreakBest = cachedStreakBest
    }
}

@Model
public final class RejectedEventBannerRecord {
    @Attribute(.unique) public var eventId: UUID
    public var reason: String
    public var detail: String?
    public var createdAt: Date
    public var dismissed: Bool

    public init(
        eventId: UUID,
        reason: String,
        detail: String? = nil,
        createdAt: Date = Date(),
        dismissed: Bool = false
    ) {
        self.eventId = eventId
        self.reason = reason
        self.detail = detail
        self.createdAt = createdAt
        self.dismissed = dismissed
    }
}

// MARK: - Catalogue Decodable Models (mirrors GET /v1/catalogue)

public struct CataloguePayload: Codable, Sendable, Equatable {
    public var exercises: [CatalogueExercise]
    public var stretchSets: [String: CatalogueStretchSet]
    public var meditations: CatalogueMeditations

    enum CodingKeys: String, CodingKey {
        case exercises
        case stretchSets = "stretch_sets"
        case meditations
    }

    public init(
        exercises: [CatalogueExercise],
        stretchSets: [String: CatalogueStretchSet],
        meditations: CatalogueMeditations
    ) {
        self.exercises = exercises
        self.stretchSets = stretchSets
        self.meditations = meditations
    }

    public func exercise(id: String) -> CatalogueExercise? {
        exercises.first { $0.id == id }
    }
}

public struct CatalogueExerciseImage: Codable, Sendable, Equatable {
    public enum Role: String, Codable, Sendable, Equatable {
        case start
        case peak
        case other
    }

    public var role: Role
    public var path: String

    public init(role: Role, path: String) {
        self.role = role
        self.path = path
    }
}

public struct CatalogueExerciseMuscles: Codable, Sendable, Equatable {
    public var primary: [String]
    public var secondary: [String]

    public init(primary: [String] = [], secondary: [String] = []) {
        self.primary = primary
        self.secondary = secondary
    }
}

public struct CatalogueExercise: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var source: String
    public var names: [String: String]
    public var description: [String: String]?
    public var instructions: [String: [String]]
    public var tips: [String: [String]]?
    public var muscles: CatalogueExerciseMuscles?
    public var difficulty: String?
    public var images: [CatalogueExerciseImage]
    public var isUnilateral: Bool
    public var block: Block?
    public var load: String?
    public var standing: Bool?
    public var emphasis: String?
    public var equipment: [String]?

    enum CodingKeys: String, CodingKey {
        case id, source, names, description, instructions, tips, muscles, difficulty, images
        case isUnilateral = "is_unilateral"
        case block, load, standing, emphasis, equipment
    }

    public func localizedName(language: String = "en") -> String {
        names[language] ?? names["en"] ?? id
    }

    public func localizedDescription(language: String = "en") -> String? {
        let text = description?[language] ?? description?["en"]
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return text
    }

    public func localizedInstructions(language: String = "en") -> [String] {
        instructions[language] ?? instructions["en"] ?? []
    }

    public func localizedTips(language: String = "en") -> [String] {
        tips?[language] ?? tips?["en"] ?? []
    }

    public var startImage: CatalogueExerciseImage? {
        images.first { $0.role == .start }
    }

    public var peakImage: CatalogueExerciseImage? {
        images.first { $0.role == .peak }
    }

    public var primaryThumbnailPath: String? {
        startImage?.path ?? images.first?.path
    }

    public var customSymbolName: String? {
        switch id {
        case "custom:exhale-reset", "exhale-reset":
            return "lungs.fill"
        case "custom:wall-angel", "wall-angel":
            return "figure.arms.open"
        default:
            return nil
        }
    }

    public var difficultyLabel: String? {
        guard let difficulty, !difficulty.isEmpty else { return nil }
        return difficulty.prefix(1).uppercased() + difficulty.dropFirst().lowercased()
    }

    public var loadLabel: String? {
        switch load {
        case "H": return "High load"
        case "M": return "Medium load"
        case "L": return "Low load"
        default: return nil
        }
    }
}

public struct CatalogueStretchSet: Codable, Sendable, Equatable {
    public var steps: [CatalogueStretchStep]
    public var totalSeconds: Int?
    public var transitionSeconds: Int?
    public var minimumActiveSeconds: Int?
}

public struct CatalogueStretchStep: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var exerciseId: String?
    public var source: String
    public var focus: [String]
    public var seconds: Int
    public var perSide: Bool
    public var cue: String?

    enum CodingKeys: String, CodingKey {
        case id
        case exerciseId = "exercise_id"
        case source, focus, seconds, perSide, cue
    }

    public var resolvedExerciseId: String {
        exerciseId ?? "\(source):\(id)"
    }
}

public struct CatalogueMeditations: Codable, Sendable, Equatable {
    public var warning: String?
    public var warnings: [String: String]?
    public var segments: CatalogueMeditationSegments?
    public var openers: [CatalogueMeditationOpener]?
    public var practices: [CatalogueMeditationPractice]?
}

public struct CatalogueMeditationSegments: Codable, Sendable, Equatable {
    public var settle: CatalogueMeditationSegment?
    public var close: CatalogueMeditationSegment?
}

public struct CatalogueMeditationSegment: Codable, Sendable, Equatable {
    public var seconds: Int
    public var title: String
    public var guidance: String
    public var cues: [String: [String]]?
}

public struct CatalogueMeditationOpenerCues: Codable, Sendable, Equatable {
    public var inhale: String
    public var holdIn: String
    public var exhale: String
    public var holdOut: String
}

public struct CatalogueMeditationOpener: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var cycles: Int
    public var seconds: Int
    public var phases: CatalogueBreathingPhases
    public var noHolds: CatalogueBreathingVariant?
    public var guidance: String?
    public var cues: [String: CatalogueMeditationOpenerCues]?
}

public struct CatalogueBreathingVariant: Codable, Sendable, Equatable {
    public var id: String
    public var name: String
    public var cycles: Int
    public var seconds: Int
    public var phases: CatalogueBreathingPhases
}

public struct CatalogueBreathingPhases: Codable, Sendable, Equatable {
    public var inhale: Int
    public var holdIn: Int
    public var exhale: Int
    public var holdOut: Int
}

public struct CatalogueMeditationAreaScript: Codable, Sendable, Equatable {
    public var id: String
    public var label: String
    public var cues: [String]
}

public struct CatalogueMeditationPracticeScript: Codable, Sendable, Equatable {
    public var intro: [String]?
    public var body: [String]?
    public var `return`: [String]?
    public var closing: [String]?
    public var areas: [CatalogueMeditationAreaScript]?
}

public struct CatalogueMeditationPractice: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var names: [String: String]?
    public var description: String?
    public var descriptions: [String: String]?
    public var icon: String?
    public var style: String
    public var areas: [String]?
    public var maxCount: Int?
    public var guidance: [String]
    public var script: [String: CatalogueMeditationPracticeScript]?

    public func localizedName(language: String = "en") -> String {
        names?[language] ?? names?["en"] ?? name
    }

    public func localizedDescription(language: String = "en") -> String {
        descriptions?[language] ?? descriptions?["en"] ?? description ?? guidance.first ?? ""
    }
}
