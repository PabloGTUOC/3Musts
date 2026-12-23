import Foundation
import SwiftData

// MARK: - WatchConnectivity Wire Payloads

public struct WatchAuthPayload: Codable, Sendable, Equatable {
    public var session: StoredSession
    public var baseURL: String

    public init(session: StoredSession, baseURL: String) {
        self.session = session
        self.baseURL = baseURL
    }
}

public struct WatchSlimPlan: Codable, Sendable, Equatable {
    public var localDate: String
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

    public init(
        localDate: String,
        stretchSet: String,
        legsExerciseId: String,
        coreExerciseId: String,
        upperExerciseId: String,
        stretchTargetSeconds: Int,
        meditateTargetSeconds: Int,
        moveTargetReps: Int,
        legsSwapped: Bool,
        coreSwapped: Bool,
        upperSwapped: Bool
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
    }

    public init(record: CachedPlanRecord) {
        self.localDate = record.localDate
        self.stretchSet = record.stretchSet
        self.legsExerciseId = record.legsExerciseId
        self.coreExerciseId = record.coreExerciseId
        self.upperExerciseId = record.upperExerciseId
        self.stretchTargetSeconds = record.stretchTargetSeconds
        self.meditateTargetSeconds = record.meditateTargetSeconds
        self.moveTargetReps = record.moveTargetReps
        self.legsSwapped = record.legsSwapped
        self.coreSwapped = record.coreSwapped
        self.upperSwapped = record.upperSwapped
    }
}

public struct WatchContextPayload: Codable, Sendable, Equatable {
    public var baseURL: String
    public var plans: [WatchSlimPlan]
    public var catalogue: CataloguePayload?
    public var breathHolds: Bool
    public var language: String
    public var appleHealthEnabled: Bool
    public var auth: WatchAuthPayload?
    public var signedOut: Bool
    public var updatedAt: Date

    public init(
        baseURL: String,
        plans: [WatchSlimPlan],
        catalogue: CataloguePayload?,
        breathHolds: Bool,
        language: String,
        appleHealthEnabled: Bool,
        auth: WatchAuthPayload? = nil,
        signedOut: Bool = false,
        updatedAt: Date = Date()
    ) {
        self.baseURL = baseURL
        self.plans = plans
        self.catalogue = catalogue
        self.breathHolds = breathHolds
        self.language = language
        self.appleHealthEnabled = appleHealthEnabled
        self.auth = auth
        self.signedOut = signedOut
        self.updatedAt = updatedAt
    }

    /// Strips heavy exercise images and long descriptions so Watch applicationContext stays compact.
    public static func slimCatalogue(from full: CataloguePayload?) -> CataloguePayload? {
        guard let full else { return nil }
        let slimExercises = full.exercises.map { ex in
            CatalogueExercise(
                id: ex.id,
                source: ex.source,
                names: ex.names,
                description: nil,
                instructions: [:],
                tips: nil,
                muscles: nil,
                difficulty: ex.difficulty,
                images: [],
                isUnilateral: ex.isUnilateral,
                block: ex.block,
                load: ex.load,
                standing: ex.standing,
                emphasis: ex.emphasis,
                equipment: ex.equipment
            )
        }
        return CataloguePayload(
            exercises: slimExercises,
            stretchSets: full.stretchSets,
            meditations: full.meditations
        )
    }
}

public struct WatchForwardedEvent: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case repEntry = "rep_entry"
        case stretchSession = "stretch_session"
        case meditationSession = "meditation_session"
        case delete = "delete"
    }

    public var id: UUID
    public var kind: Kind
    public var localDate: String?
    public var timezone: String?
    public var occurredAt: Date
    public var device: String
    public var block: Block?
    public var exerciseId: String?
    public var reps: Int?
    public var setName: String?
    public var activeSeconds: Int?
    public var practice: MeditationPracticeKind?
    public var seconds: Int?
    public var startedAt: Date?
    public var endedAt: Date?
    public var deleteTargetType: String?

    public init(
        id: UUID,
        kind: Kind,
        localDate: String? = nil,
        timezone: String? = nil,
        occurredAt: Date,
        device: String = "watch",
        block: Block? = nil,
        exerciseId: String? = nil,
        reps: Int? = nil,
        setName: String? = nil,
        activeSeconds: Int? = nil,
        practice: MeditationPracticeKind? = nil,
        seconds: Int? = nil,
        startedAt: Date? = nil,
        endedAt: Date? = nil,
        deleteTargetType: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.localDate = localDate
        self.timezone = timezone
        self.occurredAt = occurredAt
        self.device = device
        self.block = block
        self.exerciseId = exerciseId
        self.reps = reps
        self.setName = setName
        self.activeSeconds = activeSeconds
        self.practice = practice
        self.seconds = seconds
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.deleteTargetType = deleteTargetType
    }
}

// MARK: - Wire Codec Helpers

public enum WatchBridgeCodec {
    public static let authKey = "threeMustsAuthData"
    public static let contextKey = "threeMustsContextData"
    public static let eventsKey = "threeMustsEventsData"
    public static let requestAuthKey = "threeMustsRequestAuth"

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    public static func encodeAuth(_ payload: WatchAuthPayload) throws -> [String: Any] {
        [authKey: try encoder.encode(payload)]
    }

    public static func decodeAuth(from dict: [String: Any]) -> WatchAuthPayload? {
        guard let data = dict[authKey] as? Data else { return nil }
        return try? decoder.decode(WatchAuthPayload.self, from: data)
    }

    public static func encodeContext(_ payload: WatchContextPayload) throws -> [String: Any] {
        [contextKey: try encoder.encode(payload)]
    }

    public static func decodeContext(from dict: [String: Any]) -> WatchContextPayload? {
        guard let data = dict[contextKey] as? Data else { return nil }
        return try? decoder.decode(WatchContextPayload.self, from: data)
    }

    public static func encodeEvents(_ events: [WatchForwardedEvent]) throws -> [String: Any] {
        [eventsKey: try encoder.encode(events)]
    }

    public static func decodeEvents(from dict: [String: Any]) -> [WatchForwardedEvent]? {
        guard let data = dict[eventsKey] as? Data else { return nil }
        return try? decoder.decode([WatchForwardedEvent].self, from: data)
    }
}

// MARK: - Event Forwarding (Watch -> iPhone, preserving UUIDs)

public enum WatchEventForwarding {
    public static func collectPendingEvents(from context: ModelContext) throws -> [WatchForwardedEvent] {
        let pendingStatus = SyncState.pending.rawValue
        var events: [WatchForwardedEvent] = []

        let repCreates = try context.fetch(FetchDescriptor<RepEntryRecord>(
            predicate: #Predicate { $0.syncStateRaw == pendingStatus },
            sortBy: [SortDescriptor(\.occurredAt)]
        ))
        for row in repCreates {
            events.append(WatchForwardedEvent(
                id: row.id,
                kind: .repEntry,
                localDate: row.localDate,
                timezone: row.timezone,
                occurredAt: row.occurredAt,
                device: row.device,
                block: row.block,
                exerciseId: row.exerciseId,
                reps: row.reps
            ))
        }

        let stretchCreates = try context.fetch(FetchDescriptor<StretchSessionRecord>(
            predicate: #Predicate { $0.syncStateRaw == pendingStatus },
            sortBy: [SortDescriptor(\.occurredAt)]
        ))
        for row in stretchCreates {
            events.append(WatchForwardedEvent(
                id: row.id,
                kind: .stretchSession,
                localDate: row.localDate,
                timezone: row.timezone,
                occurredAt: row.occurredAt,
                device: row.device,
                setName: row.setName,
                activeSeconds: row.activeSeconds,
                startedAt: row.startedAt,
                endedAt: row.endedAt
            ))
        }

        let medCreates = try context.fetch(FetchDescriptor<MeditationSessionRecord>(
            predicate: #Predicate { $0.syncStateRaw == pendingStatus },
            sortBy: [SortDescriptor(\.occurredAt)]
        ))
        for row in medCreates {
            events.append(WatchForwardedEvent(
                id: row.id,
                kind: .meditationSession,
                localDate: row.localDate,
                timezone: row.timezone,
                occurredAt: row.occurredAt,
                device: row.device,
                practice: row.practice,
                seconds: row.seconds,
                startedAt: row.startedAt,
                endedAt: row.endedAt
            ))
        }

        let repDeletes = try context.fetch(FetchDescriptor<RepEntryRecord>(
            predicate: #Predicate { $0.deleteSyncStateRaw == pendingStatus }
        ))
        for row in repDeletes {
            events.append(WatchForwardedEvent(
                id: row.id,
                kind: .delete,
                occurredAt: row.deletedAt ?? Date(),
                device: row.device,
                deleteTargetType: "rep_entry"
            ))
        }

        let stretchDeletes = try context.fetch(FetchDescriptor<StretchSessionRecord>(
            predicate: #Predicate { $0.deleteSyncStateRaw == pendingStatus }
        ))
        for row in stretchDeletes {
            events.append(WatchForwardedEvent(
                id: row.id,
                kind: .delete,
                occurredAt: row.deletedAt ?? Date(),
                device: row.device,
                deleteTargetType: "stretch_session"
            ))
        }

        let medDeletes = try context.fetch(FetchDescriptor<MeditationSessionRecord>(
            predicate: #Predicate { $0.deleteSyncStateRaw == pendingStatus }
        ))
        for row in medDeletes {
            events.append(WatchForwardedEvent(
                id: row.id,
                kind: .delete,
                occurredAt: row.deletedAt ?? Date(),
                device: row.device,
                deleteTargetType: "meditation_session"
            ))
        }

        return events
    }

    /// Inserts forwarded Watch events into the iPhone's store preserving their exact UUIDs.
    /// Duplicate IDs are ignored so delivery/sync stays idempotent. Returns count of new mutations applied.
    @discardableResult
    public static func ingestForwardedEvents(
        _ events: [WatchForwardedEvent],
        into context: ModelContext
    ) throws -> Int {
        var applied = 0

        for event in events {
            let id = event.id
            switch event.kind {
            case .repEntry:
                guard let localDate = event.localDate,
                      let timezone = event.timezone,
                      let block = event.block,
                      let exerciseId = event.exerciseId,
                      let reps = event.reps,
                      reps > 0 else { continue }

                let existing = try context.fetch(FetchDescriptor<RepEntryRecord>(
                    predicate: #Predicate { $0.id == id }
                )).first
                if existing == nil {
                    context.insert(RepEntryRecord(
                        id: id,
                        localDate: localDate,
                        timezone: timezone,
                        block: block,
                        exerciseId: exerciseId,
                        reps: reps,
                        occurredAt: event.occurredAt,
                        device: event.device,
                        syncState: .pending
                    ))
                    applied += 1
                }

            case .stretchSession:
                guard let localDate = event.localDate,
                      let timezone = event.timezone,
                      let setName = event.setName,
                      let activeSeconds = event.activeSeconds,
                      let startedAt = event.startedAt,
                      let endedAt = event.endedAt else { continue }

                let existing = try context.fetch(FetchDescriptor<StretchSessionRecord>(
                    predicate: #Predicate { $0.id == id }
                )).first
                if existing == nil {
                    context.insert(StretchSessionRecord(
                        id: id,
                        localDate: localDate,
                        timezone: timezone,
                        setName: setName,
                        activeSeconds: activeSeconds,
                        startedAt: startedAt,
                        endedAt: endedAt,
                        occurredAt: event.occurredAt,
                        device: event.device,
                        syncState: .pending,
                        healthWritten: true // Watch owns HealthKit write for Watch-run sessions
                    ))
                    applied += 1
                }

            case .meditationSession:
                guard let localDate = event.localDate,
                      let timezone = event.timezone,
                      let practice = event.practice,
                      let seconds = event.seconds,
                      let startedAt = event.startedAt,
                      let endedAt = event.endedAt else { continue }

                let existing = try context.fetch(FetchDescriptor<MeditationSessionRecord>(
                    predicate: #Predicate { $0.id == id }
                )).first
                if existing == nil {
                    context.insert(MeditationSessionRecord(
                        id: id,
                        localDate: localDate,
                        timezone: timezone,
                        practice: practice,
                        seconds: seconds,
                        startedAt: startedAt,
                        endedAt: endedAt,
                        occurredAt: event.occurredAt,
                        device: event.device,
                        syncState: .pending,
                        healthWritten: true // Watch owns HealthKit write for Watch-run sessions
                    ))
                    applied += 1
                }

            case .delete:
                switch event.deleteTargetType {
                case "rep_entry":
                    if let existing = try context.fetch(FetchDescriptor<RepEntryRecord>(
                        predicate: #Predicate { $0.id == id }
                    )).first, existing.deletedAt == nil {
                        existing.deletedAt = event.occurredAt
                        existing.deleteSyncState = .pending
                        applied += 1
                    }
                case "stretch_session":
                    if let existing = try context.fetch(FetchDescriptor<StretchSessionRecord>(
                        predicate: #Predicate { $0.id == id }
                    )).first, existing.deletedAt == nil {
                        existing.deletedAt = event.occurredAt
                        existing.deleteSyncState = .pending
                        applied += 1
                    }
                case "meditation_session":
                    if let existing = try context.fetch(FetchDescriptor<MeditationSessionRecord>(
                        predicate: #Predicate { $0.id == id }
                    )).first, existing.deletedAt == nil {
                        existing.deletedAt = event.occurredAt
                        existing.deleteSyncState = .pending
                        applied += 1
                    }
                default:
                    break
                }
            }
        }

        if applied > 0 {
            try context.save()
        }
        return applied
    }
}
