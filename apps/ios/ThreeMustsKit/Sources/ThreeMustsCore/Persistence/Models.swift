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
    public var healthWritten: Bool = false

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
        seq: Int? = nil,
        healthWritten: Bool = false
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
        self.healthWritten = healthWritten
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
    public var healthWritten: Bool = false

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
        seq: Int? = nil,
        healthWritten: Bool = false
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
        self.healthWritten = healthWritten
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

    public func setExerciseId(_ exerciseId: String, for block: Block, markSwapped: Bool = true) {
        switch block {
        case .legs:
            legsExerciseId = exerciseId
            if markSwapped { legsSwapped = true }
        case .core:
            coreExerciseId = exerciseId
            if markSwapped { coreSwapped = true }
        case .upper:
            upperExerciseId = exerciseId
            if markSwapped { upperSwapped = true }
        }
        updatedAt = Date()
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
    public var firstTrackedDate: String?

    public init(
        key: String = "default",
        cursor: Int = 0,
        plansUpdatedAtISO: String? = nil,
        settingsUpdatedAtISO: String? = nil,
        breathHolds: Bool = true,
        language: String = "en",
        cachedStreakCurrent: Int = 0,
        cachedStreakBest: Int = 0,
        firstTrackedDate: String? = nil
    ) {
        self.key = key
        self.cursor = cursor
        self.plansUpdatedAtISO = plansUpdatedAtISO
        self.settingsUpdatedAtISO = settingsUpdatedAtISO
        self.breathHolds = breathHolds
        self.language = language
        self.cachedStreakCurrent = cachedStreakCurrent
        self.cachedStreakBest = cachedStreakBest
        self.firstTrackedDate = firstTrackedDate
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

@Model
public final class PendingSwapRecord {
    @Attribute(.unique) public var key: String
    public var localDate: String
    public var blockRaw: String
    public var exerciseId: String
    public var standingOnly: Bool
    public var createdAt: Date

    public init(
        localDate: String,
        block: Block,
        exerciseId: String,
        standingOnly: Bool = false,
        createdAt: Date = Date()
    ) {
        self.key = "\(localDate):\(block.rawValue)"
        self.localDate = localDate
        self.blockRaw = block.rawValue
        self.exerciseId = exerciseId
        self.standingOnly = standingOnly
        self.createdAt = createdAt
    }

    public var block: Block {
        Block(rawValue: blockRaw) ?? .legs
    }
}

@Model
public final class CachedDaySummaryRecord {
    @Attribute(.unique) public var localDate: String
    public var stretchDone: Bool
    public var stretchBestSeconds: Int
    public var stretchTotalSeconds: Int
    public var stretchTargetSeconds: Int
    public var meditateDone: Bool
    public var meditateBestSeconds: Int
    public var meditateTotalSeconds: Int
    public var meditateTargetSeconds: Int
    public var moveDone: Bool
    public var moveTargetReps: Int
    public var moveLegs: Int
    public var moveCore: Int
    public var moveUpper: Int
    public var complete: Bool
    public var mustsDone: Int
    public var updatedAt: Date

    public init(
        localDate: String,
        stretchDone: Bool = false,
        stretchBestSeconds: Int = 0,
        stretchTotalSeconds: Int = 0,
        stretchTargetSeconds: Int = 540,
        meditateDone: Bool = false,
        meditateBestSeconds: Int = 0,
        meditateTotalSeconds: Int = 0,
        meditateTargetSeconds: Int = 300,
        moveDone: Bool = false,
        moveTargetReps: Int = 100,
        moveLegs: Int = 0,
        moveCore: Int = 0,
        moveUpper: Int = 0,
        complete: Bool = false,
        mustsDone: Int = 0,
        updatedAt: Date = Date()
    ) {
        self.localDate = localDate
        self.stretchDone = stretchDone
        self.stretchBestSeconds = stretchBestSeconds
        self.stretchTotalSeconds = stretchTotalSeconds
        self.stretchTargetSeconds = stretchTargetSeconds
        self.meditateDone = meditateDone
        self.meditateBestSeconds = meditateBestSeconds
        self.meditateTotalSeconds = meditateTotalSeconds
        self.meditateTargetSeconds = meditateTargetSeconds
        self.moveDone = moveDone
        self.moveTargetReps = moveTargetReps
        self.moveLegs = moveLegs
        self.moveCore = moveCore
        self.moveUpper = moveUpper
        self.complete = complete
        self.mustsDone = mustsDone
        self.updatedAt = updatedAt
    }

    public func toEvaluation() -> DayEvaluation {
        DayEvaluation(
            localDate: localDate,
            stretch: StretchDayStatus(
                done: stretchDone,
                bestSeconds: stretchBestSeconds,
                totalSeconds: stretchTotalSeconds,
                targetSeconds: stretchTargetSeconds
            ),
            meditate: MeditateDayStatus(
                done: meditateDone,
                bestSeconds: meditateBestSeconds,
                totalSeconds: meditateTotalSeconds,
                targetSeconds: meditateTargetSeconds
            ),
            move: MoveDayStatus(
                done: moveDone,
                targetReps: moveTargetReps,
                legs: moveLegs,
                core: moveCore,
                upper: moveUpper
            ),
            complete: complete,
            mustsDone: mustsDone
        )
    }
}

@Model
public final class UserSettingsRecord {
    @Attribute(.unique) public var key: String
    public var workDaysCSV: String
    public var workStart: String
    public var workEnd: String
    public var nudgeInterval: Int
    public var equipmentJSON: String
    public var breathHolds: Bool
    public var language: String
    public var timezone: String
    public var updatedAt: Date
    public var pendingPatch: Bool

    public init(
        key: String = "default",
        workDaysCSV: String = "1,2,3,4,5",
        workStart: String = "09:00",
        workEnd: String = "18:00",
        nudgeInterval: Int = 90,
        equipmentJSON: String = "[]",
        breathHolds: Bool = true,
        language: String = "en",
        timezone: String = TimeZone.current.identifier,
        updatedAt: Date = Date(),
        pendingPatch: Bool = false
    ) {
        self.key = key
        self.workDaysCSV = workDaysCSV
        self.workStart = workStart
        self.workEnd = workEnd
        self.nudgeInterval = nudgeInterval
        self.equipmentJSON = equipmentJSON
        self.breathHolds = breathHolds
        self.language = language
        self.timezone = timezone
        self.updatedAt = updatedAt
        self.pendingPatch = pendingPatch
    }

    public var workDays: [Int] {
        get {
            workDaysCSV
                .split(separator: ",")
                .compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
                .filter { (1...7).contains($0) }
        }
        set {
            let sorted = Array(Set(newValue.filter { (1...7).contains($0) })).sorted()
            workDaysCSV = sorted.map(String.init).joined(separator: ",")
        }
    }

    public var equipment: [String] {
        get {
            guard let data = equipmentJSON.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode([String].self, from: data) else {
                return []
            }
            return decoded
        }
        set {
            let data = (try? JSONEncoder().encode(newValue)) ?? Data("[]".utf8)
            equipmentJSON = String(data: data, encoding: .utf8) ?? "[]"
        }
    }

    public func toValue() -> UserSettingsValue {
        UserSettingsValue(
            workDays: workDays,
            workStart: workStart,
            workEnd: workEnd,
            nudgeInterval: nudgeInterval,
            equipment: equipment,
            breathHolds: breathHolds,
            language: language,
            timezone: timezone,
            updatedAt: updatedAt
        )
    }
}

@Model
public final class CachedStreaksRecord {
    @Attribute(.unique) public var key: String
    public var overallCurrent: Int
    public var overallBest: Int
    public var stretchCurrent: Int
    public var stretchBest: Int
    public var meditateCurrent: Int
    public var meditateBest: Int
    public var moveCurrent: Int
    public var moveBest: Int
    public var updatedAt: Date

    public init(
        key: String = "default",
        overallCurrent: Int = 0,
        overallBest: Int = 0,
        stretchCurrent: Int = 0,
        stretchBest: Int = 0,
        meditateCurrent: Int = 0,
        meditateBest: Int = 0,
        moveCurrent: Int = 0,
        moveBest: Int = 0,
        updatedAt: Date = Date()
    ) {
        self.key = key
        self.overallCurrent = overallCurrent
        self.overallBest = overallBest
        self.stretchCurrent = stretchCurrent
        self.stretchBest = stretchBest
        self.meditateCurrent = meditateCurrent
        self.meditateBest = meditateBest
        self.moveCurrent = moveCurrent
        self.moveBest = moveBest
        self.updatedAt = updatedAt
    }

    public func toAllStreaks() -> AllStreaks {
        AllStreaks(
            overall: StreakCounts(current: overallCurrent, best: overallBest),
            stretch: StreakCounts(current: stretchCurrent, best: stretchBest),
            meditate: StreakCounts(current: meditateCurrent, best: meditateBest),
            move: StreakCounts(current: moveCurrent, best: moveBest)
        )
    }
}

// MARK: - Value Models for UI / Settings / Sessions / Alternatives

public struct UserSettingsValue: Codable, Equatable, Sendable {
    public var workDays: [Int]
    public var workStart: String
    public var workEnd: String
    public var nudgeInterval: Int
    public var equipment: [String]
    public var breathHolds: Bool
    public var language: String
    public var timezone: String
    public var updatedAt: Date

    public init(
        workDays: [Int] = [1, 2, 3, 4, 5],
        workStart: String = "09:00",
        workEnd: String = "18:00",
        nudgeInterval: Int = 90,
        equipment: [String] = [],
        breathHolds: Bool = true,
        language: String = "en",
        timezone: String = TimeZone.current.identifier,
        updatedAt: Date = Date()
    ) {
        self.workDays = workDays
        self.workStart = workStart
        self.workEnd = workEnd
        self.nudgeInterval = nudgeInterval
        self.equipment = equipment
        self.breathHolds = breathHolds
        self.language = language
        self.timezone = timezone
        self.updatedAt = updatedAt
    }
}

public struct SessionInfoValue: Identifiable, Equatable, Sendable {
    public var id: String
    public var deviceName: String
    public var createdAt: Date
    public var expiresAt: Date
    public var current: Bool

    public init(id: String, deviceName: String, createdAt: Date, expiresAt: Date, current: Bool) {
        self.id = id
        self.deviceName = deviceName
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.current = current
    }
}

public struct SwapAlternativeItem: Identifiable, Equatable, Sendable {
    public var id: String { exercise.id }
    public var exercise: CatalogueExercise
    public var reasonHint: String

    public init(exercise: CatalogueExercise, reasonHint: String) {
        self.exercise = exercise
        self.reasonHint = reasonHint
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
        let lang = L10n.normalizedLanguage(language)
        return names[lang] ?? names["en"] ?? id
    }

    public func localizedDescription(language: String = "en") -> String? {
        let lang = L10n.normalizedLanguage(language)
        let text = description?[lang] ?? description?["en"]
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return text
    }

    public func localizedInstructions(language: String = "en") -> [String] {
        let lang = L10n.normalizedLanguage(language)
        return instructions[lang] ?? instructions["en"] ?? []
    }

    public func localizedTips(language: String = "en") -> [String] {
        let lang = L10n.normalizedLanguage(language)
        return tips?[lang] ?? tips?["en"] ?? []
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
        difficultyLabel(language: AppGroupConfig.appLanguage)
    }

    public func difficultyLabel(language: String) -> String? {
        guard let difficulty, !difficulty.isEmpty else { return nil }
        switch difficulty.lowercased() {
        case "beginner": return L10n.string("Beginner", language: language)
        case "intermediate": return L10n.string("Intermediate", language: language)
        case "advanced": return L10n.string("Advanced", language: language)
        default: return difficulty.prefix(1).uppercased() + difficulty.dropFirst().lowercased()
        }
    }

    public var loadLabel: String? {
        loadLabel(language: AppGroupConfig.appLanguage)
    }

    public func loadLabel(language: String) -> String? {
        switch load {
        case "H": return L10n.string("High load", language: language)
        case "M": return L10n.string("Medium load", language: language)
        case "L": return L10n.string("Low load", language: language)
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
        let lang = L10n.normalizedLanguage(language)
        return names?[lang] ?? names?["en"] ?? name
    }

    public func localizedDescription(language: String = "en") -> String {
        let lang = L10n.normalizedLanguage(language)
        return descriptions?[lang] ?? descriptions?["en"] ?? description ?? guidance.first ?? ""
    }
}

// MARK: - Invites

public struct InvitePreviewValue: Equatable, Sendable {
    public var email: String
    public var expiresAt: Date

    public init(email: String, expiresAt: Date) {
        self.email = email
        self.expiresAt = expiresAt
    }
}

public struct InviteItemValue: Identifiable, Equatable, Sendable {
    public var id: String { code }
    public var code: String
    public var email: String
    public var role: String
    public var createdAt: Date
    public var expiresAt: Date
    public var acceptedAt: Date?
    public var url: String

    public var isAccepted: Bool { acceptedAt != nil }
    public func isExpired(now: Date = Date()) -> Bool {
        acceptedAt == nil && expiresAt <= now
    }
    public func isPending(now: Date = Date()) -> Bool {
        acceptedAt == nil && expiresAt > now
    }

    public init(
        code: String,
        email: String,
        role: String,
        createdAt: Date,
        expiresAt: Date,
        acceptedAt: Date?,
        url: String
    ) {
        self.code = code
        self.email = email
        self.role = role
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.acceptedAt = acceptedAt
        self.url = url
    }
}

public struct InviteListValue: Equatable, Sendable {
    public var invites: [InviteItemValue]
    public var testflightURL: String?

    public init(invites: [InviteItemValue], testflightURL: String?) {
        self.invites = invites
        self.testflightURL = testflightURL
    }
}

public struct CreatedInviteValue: Equatable, Sendable {
    public var code: String
    public var email: String
    public var role: String
    public var expiresAt: Date
    public var url: String
    public var testflightURL: String?

    public init(
        code: String,
        email: String,
        role: String,
        expiresAt: Date,
        url: String,
        testflightURL: String?
    ) {
        self.code = code
        self.email = email
        self.role = role
        self.expiresAt = expiresAt
        self.url = url
        self.testflightURL = testflightURL
    }
}
