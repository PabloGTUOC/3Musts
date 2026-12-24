import Foundation
import SwiftData
import ThreeMustsAPI

public struct SyncOutcome: Sendable, Equatable {
    public var syncedCount: Int
    public var pulledCount: Int
    public var rejectedCount: Int
    public var plansRefreshed: Bool
    public var settingsRefreshed: Bool

    public init(
        syncedCount: Int = 0,
        pulledCount: Int = 0,
        rejectedCount: Int = 0,
        plansRefreshed: Bool = false,
        settingsRefreshed: Bool = false
    ) {
        self.syncedCount = syncedCount
        self.pulledCount = pulledCount
        self.rejectedCount = rejectedCount
        self.plansRefreshed = plansRefreshed
        self.settingsRefreshed = settingsRefreshed
    }
}

/// Coordinates push/pull sync against `/v1/sync`, plan & catalogue refreshes, and media prefetching.
public actor SyncEngine {
    public static let defaultDeviceName: String = {
        #if os(watchOS)
        return "watch"
        #else
        return "iphone"
        #endif
    }()

    public static let deviceName = defaultDeviceName

    private let modelContainer: ModelContainer
    private let transport: any ThreeMustsTransport
    private let mediaCache: MediaCache
    private let shouldDownloadMedia: Bool
    private var isSyncing = false

    public init(
        modelContainer: ModelContainer,
        transport: any ThreeMustsTransport,
        mediaCache: MediaCache = MediaCache(),
        shouldDownloadMedia: Bool = {
            #if os(watchOS)
            return false
            #else
            return true
            #endif
        }()
    ) {
        self.modelContainer = modelContainer
        self.transport = transport
        self.mediaCache = mediaCache
        self.shouldDownloadMedia = shouldDownloadMedia
    }

    /// Runs a full push+pull sync loop (`while has_more`). Safe to call concurrently; coalesces if busy.
    public func sync(today: String) async throws -> SyncOutcome {
        guard !isSyncing else { return SyncOutcome() }
        isSyncing = true
        defer { isSyncing = false }

        let context = ModelContext(modelContainer)
        var outcome = SyncOutcome()

        // Flush any queued offline swaps and offline settings patches first (last-write-wins).
        let swappedOnServer = try await flushPendingSwaps(today: today, in: context)
        let settingsPushedOnServer = try await flushPendingSettings(in: context)

        var firstPass = true
        var keepLooping = true

        while keepLooping {
            let cursorRecord = try ensureCursorRecord(in: context)
            let pending = firstPass ? try collectPendingChanges(in: context) : PendingChangesBatch.empty
            firstPass = false

            let response = try await transport.sync(cursor: cursorRecord.cursor, changes: pending.changes)
            outcome.syncedCount += pending.changes.count
            outcome.pulledCount += response.changes.count
            outcome.rejectedCount += response.rejected.count

            try applyPendingResult(
                pending: pending,
                rejected: response.rejected,
                in: context
            )
            try applyServerChanges(response.changes, in: context, cursorRecord: cursorRecord)

            cursorRecord.cursor = response.cursor
            if cursorRecord.firstTrackedDate == nil {
                cursorRecord.firstTrackedDate = today
            }

            let remotePlansUpdated = response.plansUpdatedAt.map { isoString($0) }
            let remoteSettingsUpdated = response.settingsUpdatedAt.map { isoString($0) }

            let shouldRefreshPlans = swappedOnServer || (remotePlansUpdated != nil && remotePlansUpdated != cursorRecord.plansUpdatedAtISO)
            let shouldRefreshSettings = !settingsPushedOnServer && remoteSettingsUpdated != nil && remoteSettingsUpdated != cursorRecord.settingsUpdatedAtISO

            if shouldRefreshSettings {
                if let settings = try? await transport.fetchSettings() {
                    try applyRemoteSettings(settings, in: context, cursorRecord: cursorRecord)
                    outcome.settingsRefreshed = true
                }
            }

            if shouldRefreshPlans {
                let toDate = DateCutoff.addDays(today, delta: 13)
                if let plans = try? await transport.fetchPlans(from: today, to: toDate, today: today) {
                    try upsertPlans(plans, in: context)
                    if let latest = plans.map(\.updatedAt).max() {
                        cursorRecord.plansUpdatedAtISO = isoString(latest)
                    } else {
                        cursorRecord.plansUpdatedAtISO = remotePlansUpdated
                    }
                    outcome.plansRefreshed = true
                }
            }

            // Always validate catalogue ETag so server-side content updates refresh automatically
            _ = try? await refreshCatalogueAndMedia(in: context, progress: nil)

            try context.save()
            keepLooping = response.hasMore
        }

        return outcome
    }

    /// Initial bootstrap after sign-in: downloads 14 days of plans, settings, catalogue, and all exercise images.
    public func bootstrap(
        today: String,
        onProgress: @escaping @Sendable (Double, String) -> Void
    ) async throws {
        let context = ModelContext(modelContainer)
        let cursorRecord = try ensureCursorRecord(in: context)
        if cursorRecord.firstTrackedDate == nil {
            cursorRecord.firstTrackedDate = today
        }

        let uiLang = AppGroupConfig.appLanguage == "en"
            ? L10n.preferredDeviceLanguage()
            : AppGroupConfig.appLanguage

        onProgress(0.10, L10n.string("Loading settings…", language: uiLang))
        if let settings = try? await transport.fetchSettings() {
            try applyRemoteSettings(settings, in: context, cursorRecord: cursorRecord)
        }

        onProgress(0.25, L10n.string("Downloading 14-day plan…", language: uiLang))
        let toDate = DateCutoff.addDays(today, delta: 13)
        let plans = try await transport.fetchPlans(from: today, to: toDate, today: today)
        try upsertPlans(plans, in: context)
        if let latest = plans.map(\.updatedAt).max() {
            cursorRecord.plansUpdatedAtISO = isoString(latest)
        }
        try context.save()

        onProgress(0.45, L10n.string("Downloading exercise catalogue…", language: uiLang))
        _ = try await refreshCatalogueAndMedia(in: context) { fraction in
            let scaled = 0.50 + fraction * 0.45
            onProgress(scaled, L10n.string("Caching exercise illustrations…", language: uiLang))
        }

        onProgress(0.96, L10n.string("Syncing history…", language: uiLang))
        _ = try? await sync(today: today)
        onProgress(1.0, L10n.string("Ready", language: uiLang))
    }

    public func refreshCatalogueAndMedia(
        in context: ModelContext? = nil,
        progress: (@Sendable (Double) -> Void)?
    ) async throws -> CataloguePayload? {
        let ctx = context ?? ModelContext(modelContainer)
        let existingCache = try ctx.fetch(FetchDescriptor<CatalogueCacheRecord>()).first
        let decodedExisting: CataloguePayload? = existingCache.flatMap {
            try? JSONDecoder().decode(CataloguePayload.self, from: $0.jsonData)
        }
        let ifNoneMatch = decodedExisting != nil ? existingCache?.etag : nil
        let fetched = try await transport.fetchCatalogue(ifNoneMatch: ifNoneMatch)

        let payload: CataloguePayload
        if let fetched {
            if let existingCache {
                existingCache.jsonData = fetched.data
                existingCache.etag = fetched.etag ?? ""
                existingCache.updatedAt = Date()
            } else {
                ctx.insert(CatalogueCacheRecord(
                    key: "default",
                    jsonData: fetched.data,
                    etag: fetched.etag ?? ""
                ))
            }
            try ctx.save()
            payload = fetched.payload
        } else if let decodedExisting {
            payload = decodedExisting
        } else {
            return nil
        }

        let allImagePaths = shouldDownloadMedia
            ? Array(Set(payload.exercises.flatMap { $0.images.map(\.path) })).sorted()
            : []
        if !allImagePaths.isEmpty {
            for (idx, path) in allImagePaths.enumerated() {
                if await !mediaCache.hasCachedImage(for: path) {
                    if let data = try? await transport.downloadMedia(relativePath: path) {
                        try? await mediaCache.store(data, for: path)
                    }
                }
                progress?(Double(idx + 1) / Double(allImagePaths.count))
            }
        } else {
            progress?(1.0)
        }

        return payload
    }

    // MARK: - Pending Event Collection & Application

    private struct PendingChangesBatch {
        var changes: [Components.Schemas.SyncChange]
        var createdRepIDs: [UUID]
        var deletedRepIDs: [UUID]
        var createdStretchIDs: [UUID]
        var deletedStretchIDs: [UUID]
        var createdMeditationIDs: [UUID]
        var deletedMeditationIDs: [UUID]

        static let empty = PendingChangesBatch(
            changes: [],
            createdRepIDs: [],
            deletedRepIDs: [],
            createdStretchIDs: [],
            deletedStretchIDs: [],
            createdMeditationIDs: [],
            deletedMeditationIDs: []
        )
    }

    private func collectPendingChanges(in context: ModelContext) throws -> PendingChangesBatch {
        var batch = PendingChangesBatch.empty

        let pendingStatus = SyncState.pending.rawValue

        // 1. Rep entries (created pending, then deletes pending)
        let repCreates = try context.fetch(FetchDescriptor<RepEntryRecord>(
            predicate: #Predicate { $0.syncStateRaw == pendingStatus },
            sortBy: [SortDescriptor(\.occurredAt)]
        ))
        for row in repCreates {
            let block = Components.Schemas.Block(rawValue: row.blockRaw) ?? .legs
            batch.changes.append(.RepEntryChange(.init(
                _type: .repEntry,
                id: row.id.uuidString.lowercased(),
                localDate: row.localDate,
                timezone: row.timezone,
                block: block,
                exerciseId: row.exerciseId,
                reps: row.reps,
                occurredAt: row.occurredAt,
                device: row.device
            )))
            batch.createdRepIDs.append(row.id)
        }

        // 2. Stretch sessions
        let stretchCreates = try context.fetch(FetchDescriptor<StretchSessionRecord>(
            predicate: #Predicate { $0.syncStateRaw == pendingStatus },
            sortBy: [SortDescriptor(\.occurredAt)]
        ))
        for row in stretchCreates {
            let setName = Components.Schemas.StretchSetName(rawValue: row.setName) ?? .a
            batch.changes.append(.StretchSessionChange(.init(
                _type: .stretchSession,
                id: row.id.uuidString.lowercased(),
                localDate: row.localDate,
                timezone: row.timezone,
                set: setName,
                activeSeconds: row.activeSeconds,
                startedAt: row.startedAt,
                endedAt: row.endedAt,
                occurredAt: row.occurredAt,
                device: row.device
            )))
            batch.createdStretchIDs.append(row.id)
        }

        // 3. Meditation sessions
        let medCreates = try context.fetch(FetchDescriptor<MeditationSessionRecord>(
            predicate: #Predicate { $0.syncStateRaw == pendingStatus },
            sortBy: [SortDescriptor(\.occurredAt)]
        ))
        for row in medCreates {
            let practice = Components.Schemas.MeditationPractice(rawValue: row.practiceRaw) ?? .breathObservation
            batch.changes.append(.MeditationSessionChange(.init(
                _type: .meditationSession,
                id: row.id.uuidString.lowercased(),
                localDate: row.localDate,
                timezone: row.timezone,
                practice: practice,
                seconds: row.seconds,
                startedAt: row.startedAt,
                endedAt: row.endedAt,
                occurredAt: row.occurredAt,
                device: row.device
            )))
            batch.createdMeditationIDs.append(row.id)
        }

        // 4. Pending deletes
        let repDeletes = try context.fetch(FetchDescriptor<RepEntryRecord>(
            predicate: #Predicate { $0.deleteSyncStateRaw == pendingStatus }
        ))
        for row in repDeletes {
            batch.changes.append(.DeleteChange(.init(
                _type: .delete,
                targetType: .repEntry,
                id: row.id.uuidString.lowercased(),
                occurredAt: row.deletedAt ?? Date()
            )))
            batch.deletedRepIDs.append(row.id)
        }

        let stretchDeletes = try context.fetch(FetchDescriptor<StretchSessionRecord>(
            predicate: #Predicate { $0.deleteSyncStateRaw == pendingStatus }
        ))
        for row in stretchDeletes {
            batch.changes.append(.DeleteChange(.init(
                _type: .delete,
                targetType: .stretchSession,
                id: row.id.uuidString.lowercased(),
                occurredAt: row.deletedAt ?? Date()
            )))
            batch.deletedStretchIDs.append(row.id)
        }

        let medDeletes = try context.fetch(FetchDescriptor<MeditationSessionRecord>(
            predicate: #Predicate { $0.deleteSyncStateRaw == pendingStatus }
        ))
        for row in medDeletes {
            batch.changes.append(.DeleteChange(.init(
                _type: .delete,
                targetType: .meditationSession,
                id: row.id.uuidString.lowercased(),
                occurredAt: row.deletedAt ?? Date()
            )))
            batch.deletedMeditationIDs.append(row.id)
        }

        return batch
    }

    private func applyPendingResult(
        pending: PendingChangesBatch,
        rejected: [Components.Schemas.SyncRejectedItem],
        in context: ModelContext
    ) throws {
        var rejectedById: [String: Components.Schemas.SyncRejectedItem] = [:]
        for item in rejected {
            rejectedById[item.id.lowercased()] = item
            if let uuid = UUID(uuidString: item.id) {
                let existing = try context.fetch(FetchDescriptor<RejectedEventBannerRecord>(
                    predicate: #Predicate { $0.eventId == uuid }
                )).first
                if existing == nil {
                    context.insert(RejectedEventBannerRecord(
                        eventId: uuid,
                        reason: item.reason.rawValue,
                        detail: item.detail
                    ))
                }
            }
        }

        for id in pending.createdRepIDs {
            if let row = try fetchRep(id: id, in: context) {
                if let rej = rejectedById[id.uuidString.lowercased()] {
                    row.syncState = .rejected
                    row.rejectReason = rej.reason.rawValue
                } else {
                    row.syncState = .synced
                }
            }
        }
        for id in pending.deletedRepIDs {
            if let row = try fetchRep(id: id, in: context) {
                if let rej = rejectedById[id.uuidString.lowercased()] {
                    row.deleteSyncState = .rejected
                    row.rejectReason = rej.reason.rawValue
                } else {
                    row.deleteSyncState = .synced
                }
            }
        }

        for id in pending.createdStretchIDs {
            if let row = try fetchStretch(id: id, in: context) {
                if let rej = rejectedById[id.uuidString.lowercased()] {
                    row.syncState = .rejected
                    row.rejectReason = rej.reason.rawValue
                } else {
                    row.syncState = .synced
                }
            }
        }
        for id in pending.deletedStretchIDs {
            if let row = try fetchStretch(id: id, in: context) {
                if let rej = rejectedById[id.uuidString.lowercased()] {
                    row.deleteSyncState = .rejected
                    row.rejectReason = rej.reason.rawValue
                } else {
                    row.deleteSyncState = .synced
                }
            }
        }

        for id in pending.createdMeditationIDs {
            if let row = try fetchMeditation(id: id, in: context) {
                if let rej = rejectedById[id.uuidString.lowercased()] {
                    row.syncState = .rejected
                    row.rejectReason = rej.reason.rawValue
                } else {
                    row.syncState = .synced
                }
            }
        }
        for id in pending.deletedMeditationIDs {
            if let row = try fetchMeditation(id: id, in: context) {
                if let rej = rejectedById[id.uuidString.lowercased()] {
                    row.deleteSyncState = .rejected
                    row.rejectReason = rej.reason.rawValue
                } else {
                    row.deleteSyncState = .synced
                }
            }
        }
    }

    private func applyServerChanges(
        _ changes: [Components.Schemas.SyncServerChange],
        in context: ModelContext,
        cursorRecord: SyncCursorRecord? = nil
    ) throws {
        func recordEarliestDate(_ localDate: String) {
            guard let cursorRecord else { return }
            if let existing = cursorRecord.firstTrackedDate {
                if localDate < existing {
                    cursorRecord.firstTrackedDate = localDate
                }
            } else {
                cursorRecord.firstTrackedDate = localDate
            }
        }

        for item in changes {
            guard let uuid = UUID(uuidString: item.id) else { continue }
            switch item._type {
            case .repEntry:
                guard let localDate = item.localDate,
                      let timezone = item.timezone,
                      let blockRaw = item.block?.rawValue,
                      let exerciseId = item.exerciseId,
                      let reps = item.reps,
                      let occurredAt = item.occurredAt,
                      let device = item.device else { continue }
                if item.deletedAt == nil {
                    recordEarliestDate(localDate)
                }

                if let existing = try fetchRep(id: uuid, in: context) {
                    existing.deletedAt = item.deletedAt ?? existing.deletedAt
                    existing.syncState = .synced
                    existing.seq = item.seq
                    if item.deletedAt != nil {
                        existing.deleteSyncState = .synced
                    }
                } else {
                    let record = RepEntryRecord(
                        id: uuid,
                        localDate: localDate,
                        timezone: timezone,
                        block: Block(rawValue: blockRaw) ?? .legs,
                        exerciseId: exerciseId,
                        reps: reps,
                        occurredAt: occurredAt,
                        device: device,
                        deletedAt: item.deletedAt,
                        syncState: .synced,
                        deleteSyncState: item.deletedAt != nil ? .synced : nil,
                        seq: item.seq
                    )
                    context.insert(record)
                }

            case .stretchSession:
                guard let localDate = item.localDate,
                      let timezone = item.timezone,
                      let setName = item.set?.rawValue,
                      let activeSeconds = item.activeSeconds,
                      let startedAt = item.startedAt,
                      let endedAt = item.endedAt,
                      let occurredAt = item.occurredAt,
                      let device = item.device else { continue }
                if item.deletedAt == nil {
                    recordEarliestDate(localDate)
                }

                if let existing = try fetchStretch(id: uuid, in: context) {
                    existing.deletedAt = item.deletedAt ?? existing.deletedAt
                    existing.syncState = .synced
                    existing.seq = item.seq
                    if item.deletedAt != nil {
                        existing.deleteSyncState = .synced
                    }
                } else {
                    let record = StretchSessionRecord(
                        id: uuid,
                        localDate: localDate,
                        timezone: timezone,
                        setName: setName,
                        activeSeconds: activeSeconds,
                        startedAt: startedAt,
                        endedAt: endedAt,
                        occurredAt: occurredAt,
                        device: device,
                        deletedAt: item.deletedAt,
                        syncState: .synced,
                        deleteSyncState: item.deletedAt != nil ? .synced : nil,
                        seq: item.seq
                    )
                    context.insert(record)
                }

            case .meditationSession:
                guard let localDate = item.localDate,
                      let timezone = item.timezone,
                      let practiceRaw = item.practice?.rawValue,
                      let seconds = item.seconds,
                      let startedAt = item.startedAt,
                      let endedAt = item.endedAt,
                      let occurredAt = item.occurredAt,
                      let device = item.device else { continue }
                if item.deletedAt == nil {
                    recordEarliestDate(localDate)
                }

                if let existing = try fetchMeditation(id: uuid, in: context) {
                    existing.deletedAt = item.deletedAt ?? existing.deletedAt
                    existing.syncState = .synced
                    existing.seq = item.seq
                    if item.deletedAt != nil {
                        existing.deleteSyncState = .synced
                    }
                } else {
                    let record = MeditationSessionRecord(
                        id: uuid,
                        localDate: localDate,
                        timezone: timezone,
                        practice: MeditationPracticeKind(rawValue: practiceRaw) ?? .breathObservation,
                        seconds: seconds,
                        startedAt: startedAt,
                        endedAt: endedAt,
                        occurredAt: occurredAt,
                        device: device,
                        deletedAt: item.deletedAt,
                        syncState: .synced,
                        deleteSyncState: item.deletedAt != nil ? .synced : nil,
                        seq: item.seq
                    )
                    context.insert(record)
                }

            case .delete:
                guard let targetType = item.targetType else { continue }
                let deletedTime = item.deletedAt ?? item.occurredAt ?? Date()
                switch targetType {
                case .repEntry:
                    if let existing = try fetchRep(id: uuid, in: context) {
                        existing.deletedAt = deletedTime
                        existing.deleteSyncState = .synced
                    }
                case .stretchSession:
                    if let existing = try fetchStretch(id: uuid, in: context) {
                        existing.deletedAt = deletedTime
                        existing.deleteSyncState = .synced
                    }
                case .meditationSession:
                    if let existing = try fetchMeditation(id: uuid, in: context) {
                        existing.deletedAt = deletedTime
                        existing.deleteSyncState = .synced
                    }
                }
            }
        }
    }

    private func flushPendingSwaps(today: String, in context: ModelContext) async throws -> Bool {
        let swaps = try context.fetch(FetchDescriptor<PendingSwapRecord>(
            sortBy: [SortDescriptor(\.createdAt)]
        ))
        guard !swaps.isEmpty else { return false }

        var anySwapped = false
        for swap in swaps {
            do {
                let res = try await transport.swapPlanExercise(
                    date: swap.localDate,
                    block: swap.block,
                    exerciseId: swap.exerciseId,
                    standingOnly: swap.standingOnly,
                    today: today
                )
                try upsertPlans([res.plan] + res.updatedPlans, in: context)
                context.delete(swap)
                anySwapped = true
            } catch APIError.server(let code, let msg) where code == 400 {
                // Day locked or invalid exercise: drop queued swap and surface banner
                context.delete(swap)
                context.insert(RejectedEventBannerRecord(
                    eventId: UUID(),
                    reason: "day_locked",
                    detail: msg
                ))
            }
        }
        try context.save()
        return anySwapped
    }

    private func flushPendingSettings(in context: ModelContext) async throws -> Bool {
        guard let record = try context.fetch(FetchDescriptor<UserSettingsRecord>()).first,
              record.pendingPatch else {
            return false
        }

        let lang = Components.Schemas.UserSettingsPatch.LanguagePayload(rawValue: record.language) ?? .en
        let patch = Components.Schemas.UserSettingsPatch(
            workHours: .init(days: record.workDays, start: record.workStart, end: record.workEnd),
            nudgeInterval: record.nudgeInterval,
            equipment: record.equipment,
            breathHolds: record.breathHolds,
            language: lang,
            timezone: record.timezone
        )
        let updated = try await transport.updateSettings(patch)
        let cursorRecord = try ensureCursorRecord(in: context)
        try applyRemoteSettings(updated, in: context, cursorRecord: cursorRecord)
        record.pendingPatch = false
        try context.save()
        return true
    }

    private func applyRemoteSettings(
        _ settings: Components.Schemas.UserSettings,
        in context: ModelContext,
        cursorRecord: SyncCursorRecord
    ) throws {
        cursorRecord.breathHolds = settings.breathHolds
        cursorRecord.language = settings.language.rawValue
        cursorRecord.settingsUpdatedAtISO = isoString(settings.updatedAt)

        let record = try context.fetch(FetchDescriptor<UserSettingsRecord>()).first ?? {
            let created = UserSettingsRecord()
            context.insert(created)
            return created
        }()
        record.workDays = settings.workHours.days
        record.workStart = settings.workHours.start
        record.workEnd = settings.workHours.end
        record.nudgeInterval = settings.nudgeInterval
        record.equipment = settings.equipment
        record.breathHolds = settings.breathHolds
        record.language = settings.language.rawValue
        record.timezone = settings.timezone
        record.updatedAt = settings.updatedAt
        record.pendingPatch = false
    }

    private func upsertPlans(_ plans: [Components.Schemas.DailyPlan], in context: ModelContext) throws {
        for plan in plans {
            let date = plan.localDate
            let existing = try context.fetch(FetchDescriptor<CachedPlanRecord>(
                predicate: #Predicate { $0.localDate == date }
            )).first
            if let existing {
                existing.stretchSet = plan.stretchSet.rawValue
                existing.legsExerciseId = plan.legsExerciseId
                existing.coreExerciseId = plan.coreExerciseId
                existing.upperExerciseId = plan.upperExerciseId
                existing.stretchTargetSeconds = plan.stretchTargetSeconds
                existing.meditateTargetSeconds = plan.meditateTargetSeconds
                existing.moveTargetReps = plan.moveTargetReps
                existing.legsSwapped = plan.swapped.legs
                existing.coreSwapped = plan.swapped.core
                existing.upperSwapped = plan.swapped.upper
                existing.updatedAt = plan.updatedAt
            } else {
                context.insert(CachedPlanRecord(
                    localDate: plan.localDate,
                    stretchSet: plan.stretchSet.rawValue,
                    legsExerciseId: plan.legsExerciseId,
                    coreExerciseId: plan.coreExerciseId,
                    upperExerciseId: plan.upperExerciseId,
                    stretchTargetSeconds: plan.stretchTargetSeconds,
                    meditateTargetSeconds: plan.meditateTargetSeconds,
                    moveTargetReps: plan.moveTargetReps,
                    legsSwapped: plan.swapped.legs,
                    coreSwapped: plan.swapped.core,
                    upperSwapped: plan.swapped.upper,
                    updatedAt: plan.updatedAt
                ))
            }
        }
    }

    private func ensureCursorRecord(in context: ModelContext) throws -> SyncCursorRecord {
        if let existing = try context.fetch(FetchDescriptor<SyncCursorRecord>()).first {
            return existing
        }
        let created = SyncCursorRecord()
        context.insert(created)
        try context.save()
        return created
    }

    private func fetchRep(id: UUID, in context: ModelContext) throws -> RepEntryRecord? {
        try context.fetch(FetchDescriptor<RepEntryRecord>(predicate: #Predicate { $0.id == id })).first
    }

    private func fetchStretch(id: UUID, in context: ModelContext) throws -> StretchSessionRecord? {
        try context.fetch(FetchDescriptor<StretchSessionRecord>(predicate: #Predicate { $0.id == id })).first
    }

    private func fetchMeditation(id: UUID, in context: ModelContext) throws -> MeditationSessionRecord? {
        try context.fetch(FetchDescriptor<MeditationSessionRecord>(predicate: #Predicate { $0.id == id })).first
    }

    private func isoString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}
