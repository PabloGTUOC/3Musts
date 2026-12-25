import Foundation
import SwiftData
import Testing
@testable import ThreeMustsAPI
@testable import ThreeMustsCore
@testable import ThreeMustsKit

@Test("Must and Block cases match backend contract")
func enumRawValuesMatchContract() {
    #expect(Must.allCases.map(\.rawValue) == ["stretch", "meditate", "move"])
    #expect(Block.allCases.map(\.rawValue) == ["legs", "core", "upper"])
}

@Test("Day rules: over-100 reps do not carry over across blocks")
func over100DoesNotCarryOver() {
    let eval = DayRules.evaluateDay(
        localDate: "2026-12-23",
        targets: DayTargets(stretchSeconds: 540, meditateSeconds: 300, moveReps: 100),
        repEntries: [
            RepEventInput(localDate: "2026-12-23", block: .legs, exerciseId: "repdb:bodyweight-squat", reps: 140),
            RepEventInput(localDate: "2026-12-23", block: .core, exerciseId: "repdb:dead-bug", reps: 80),
            RepEventInput(localDate: "2026-12-23", block: .upper, exerciseId: "repdb:push-up", reps: 100)
        ],
        stretchSessions: [
            StretchEventInput(localDate: "2026-12-23", activeSeconds: 540)
        ],
        meditationSessions: [
            MeditationEventInput(localDate: "2026-12-23", seconds: 300)
        ]
    )

    #expect(eval.stretch.done == true)
    #expect(eval.meditate.done == true)
    #expect(eval.move.legs == 140)
    #expect(eval.move.core == 80)
    #expect(eval.move.upper == 100)
    #expect(eval.move.totalReps == 320)
    #expect(eval.move.done == false)
    #expect(eval.complete == false)
    #expect(eval.mustsDone == 2)
}

@Test("Day rules: post-swap reps in the same block count together")
func postSwapRepsCountTogether() {
    let eval = DayRules.evaluateDay(
        localDate: "2026-12-23",
        targets: DayTargets(stretchSeconds: 540, meditateSeconds: 300, moveReps: 100),
        repEntries: [
            RepEventInput(localDate: "2026-12-23", block: .legs, exerciseId: "repdb:bodyweight-squat", reps: 40),
            RepEventInput(localDate: "2026-12-23", block: .legs, exerciseId: "repdb:glute-bridge", reps: 60),
            RepEventInput(localDate: "2026-12-23", block: .core, exerciseId: "repdb:dead-bug", reps: 100),
            RepEventInput(localDate: "2026-12-23", block: .upper, exerciseId: "repdb:push-up", reps: 100),
            // Deleted entry must be ignored
            RepEventInput(localDate: "2026-12-23", block: .core, exerciseId: "repdb:dead-bug", reps: 25, isDeleted: true)
        ],
        stretchSessions: [
            StretchEventInput(localDate: "2026-12-23", activeSeconds: 582)
        ],
        meditationSessions: [
            MeditationEventInput(localDate: "2026-12-23", seconds: 300)
        ]
    )

    #expect(eval.move.legs == 100)
    #expect(eval.move.core == 100)
    #expect(eval.move.done == true)
    #expect(eval.complete == true)
    #expect(eval.mustsDone == 3)
}

@Test("Cut-off check enforces same calendar day in local timezone")
func sameDayCutoffCheck() {
    let formatter = ISO8601DateFormatter()
    // 2026-12-23 23:55 Europe/Madrid (UTC+1) = 22:55 UTC -> valid for 2026-12-23
    let beforeMidnight = formatter.date(from: "2026-12-23T22:55:00Z")!
    // 2026-12-24 00:05 Europe/Madrid (UTC+1) = 23:05 UTC -> rejected for 2026-12-23
    let afterMidnight = formatter.date(from: "2026-12-23T23:05:00Z")!

    #expect(DateCutoff.isWithinSameDayCutoff(localDate: "2026-12-23", timeZoneIdentifier: "Europe/Madrid", occurredAt: beforeMidnight) == true)
    #expect(DateCutoff.isWithinSameDayCutoff(localDate: "2026-12-23", timeZoneIdentifier: "Europe/Madrid", occurredAt: afterMidnight) == false)
}

private actor MockSyncTransport: ThreeMustsTransport {
    var sentBatches: [[Components.Schemas.SyncChange]] = []
    private var nextCursor = 10

    func login(email: String, password: String, deviceName: String) async throws -> StoredSession {
        StoredSession(accessToken: "a", refreshToken: "r", userId: "u", name: "n", email: email, timezone: "Europe/Madrid")
    }

    func createDeviceToken(deviceName: String) async throws -> StoredSession {
        StoredSession(accessToken: "wa", refreshToken: "wr", userId: "u", name: "n", email: "dev@3musts.local", timezone: "Europe/Madrid")
    }

    func sync(cursor: Int, changes: [Components.Schemas.SyncChange]) async throws -> Components.Schemas.SyncResponse {
        sentBatches.append(changes)
        nextCursor += changes.count
        return Components.Schemas.SyncResponse(
            cursor: nextCursor,
            changes: [],
            hasMore: false,
            rejected: []
        )
    }

    func fetchPlans(from: String, to: String, today: String) async throws -> [Components.Schemas.DailyPlan] { [] }
    func fetchPlanAlternatives(date: String, block: Block, standingOnly: Bool, today: String) async throws -> [String] { [] }
    func swapPlanExercise(date: String, block: Block, exerciseId: String?, standingOnly: Bool, today: String) async throws -> Components.Schemas.SwapResponse {
        fatalError("unused")
    }
    func fetchCatalogue(ifNoneMatch: String?) async throws -> (payload: CataloguePayload, data: Data, etag: String?)? { nil }
    func fetchSettings() async throws -> Components.Schemas.UserSettings {
        fatalError("unused")
    }
    func updateSettings(_ patch: Components.Schemas.UserSettingsPatch) async throws -> Components.Schemas.UserSettings {
        fatalError("unused")
    }
    func fetchStatsSummary(today: String) async throws -> Components.Schemas.StatsSummaryResponse {
        fatalError("unused")
    }
    func fetchStatsDays(from: String, to: String) async throws -> [Components.Schemas.DayStatus] { [] }
    func listSessions() async throws -> [Components.Schemas.SessionInfo] { [] }
    func revokeSession(id: String) async throws {}
    func logout() async throws {}
    func downloadMedia(relativePath: String) async throws -> Data { Data() }
    func lookupInvite(code: String) async throws -> InvitePreviewValue { fatalError("unused") }
    func acceptInvite(code: String, name: String, password: String, timezone: String, deviceName: String) async throws -> StoredSession { fatalError("unused") }
    func listInvites() async throws -> InviteListValue { InviteListValue(invites: [], testflightURL: nil) }
    func createInvite(email: String, role: String) async throws -> CreatedInviteValue { fatalError("unused") }
    func revokeInvite(code: String) async throws {}
}

@Test("SyncEngine outbox idempotency sends each event id once")
func syncOutboxIdempotency() async throws {
    let container = try PersistenceContainer.makeContainer(inMemory: true)
    let context = ModelContext(container)
    let entryId = UUID()

    context.insert(RepEntryRecord(
        id: entryId,
        localDate: "2026-12-23",
        timezone: "Europe/Madrid",
        block: .legs,
        exerciseId: "repdb:bodyweight-squat",
        reps: 20,
        occurredAt: Date(),
        device: "iphone",
        syncState: .pending
    ))
    try context.save()

    let transport = MockSyncTransport()
    let engine = SyncEngine(modelContainer: container, transport: transport)

    let firstOutcome = try await engine.sync(today: "2026-12-23")
    let secondOutcome = try await engine.sync(today: "2026-12-23")

    let batches = await transport.sentBatches
    #expect(firstOutcome.syncedCount == 1)
    #expect(secondOutcome.syncedCount == 0)
    #expect(batches.count == 2)
    #expect(batches[0].count == 1)
    #expect(batches[1].isEmpty)
}

@Test("ActiveIntervalTimer excludes paused time and MeditationTimeline matches target duration")
func timerAndMeditationTimeline() {
    var timer = ActiveIntervalTimer()
    let t0 = Date(timeIntervalSince1970: 1000)
    timer.start(at: t0)
    timer.pause(at: t0.addingTimeInterval(30))
    timer.resume(at: t0.addingTimeInterval(90))
    let active = timer.elapsedActiveSeconds(at: t0.addingTimeInterval(120))
    #expect(Int(active) == 60)

    let timeline = MeditationTimeline(
        targetSeconds: 300,
        practice: .bodyScan,
        opener: .box,
        breathHolds: true,
        catalogue: nil
    )
    let totalDuration = timeline.segments.reduce(0) { $0 + $1.duration }
    #expect(Int(totalDuration) == 300)
    let bodyScanSegments = timeline.segments.filter {
        if case .main(.bodyScan, _) = $0.kind { return true }
        return false
    }
    #expect(bodyScanSegments.count == 8)
}

// MARK: - M2c NudgeScheduler Tests

private func makeLocalDate(year: Int, month: Int, day: Int, hour: Int, minute: Int, timeZone: TimeZone) -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    var comps = DateComponents()
    comps.calendar = cal
    comps.timeZone = timeZone
    comps.year = year
    comps.month = month
    comps.day = day
    comps.hour = hour
    comps.minute = minute
    comps.second = 0
    return cal.date(from: comps)!
}

@Test("NudgeScheduler: weekday schedule, no nudges on weekends, none when reps done, 20:30 only if incomplete")
func nudgeSchedulerRules() {
    let tz = TimeZone(identifier: "Europe/Berlin")!
    let settings = UserSettingsValue(
        workDays: [1, 2, 3, 4, 5],
        workStart: "09:00",
        workEnd: "18:00",
        nudgeInterval: 90
    )

    // 1. Wednesday 2026-12-23 at 08:30 -> 7 rep nudges (09:00..18:00 step 90m) + 1 evening 20:30
    let wedMorning = makeLocalDate(year: 2026, month: 12, day: 23, hour: 8, minute: 30, timeZone: tz)
    let wedNudges = NudgeScheduler.buildSchedule(
        settings: settings,
        now: wedMorning,
        timeZone: tz,
        remainingReps: RemainingRepsByBlock(legs: 40, core: 100, upper: 65),
        missingMusts: [.stretch, .meditate, .move],
        isDayComplete: false
    )
    let repNudges = wedNudges.filter { $0.categoryIdentifier == NudgeCategory.reps }
    let eveningNudges = wedNudges.filter { $0.categoryIdentifier == NudgeCategory.evening }
    #expect(repNudges.count == 7)
    #expect(repNudges.first?.body == "Legs 40 left · Core 100 left · Upper 65 left")
    #expect(eveningNudges.count == 1)
    #expect(eveningNudges.first?.fireDate == makeLocalDate(year: 2026, month: 12, day: 23, hour: 20, minute: 30, timeZone: tz))

    // 2. Weekend Saturday 2026-12-26 -> 0 rep nudges, 20:30 still scheduled if incomplete
    let satMorning = makeLocalDate(year: 2026, month: 12, day: 26, hour: 8, minute: 30, timeZone: tz)
    let satNudges = NudgeScheduler.buildSchedule(
        settings: settings,
        now: satMorning,
        timeZone: tz,
        remainingReps: RemainingRepsByBlock(legs: 100, core: 100, upper: 100),
        missingMusts: [.stretch, .meditate, .move],
        isDayComplete: false
    )
    #expect(satNudges.filter { $0.categoryIdentifier == NudgeCategory.reps }.isEmpty)
    #expect(satNudges.filter { $0.categoryIdentifier == NudgeCategory.evening }.count == 1)

    // 3. Reps done on weekday, stretch still missing -> 0 rep nudges, 20:30 present
    let repsDoneIncomplete = NudgeScheduler.buildSchedule(
        settings: settings,
        now: wedMorning,
        timeZone: tz,
        remainingReps: RemainingRepsByBlock(legs: 0, core: 0, upper: 0),
        missingMusts: [.stretch],
        isDayComplete: false
    )
    #expect(repsDoneIncomplete.filter { $0.categoryIdentifier == NudgeCategory.reps }.isEmpty)
    #expect(repsDoneIncomplete.filter { $0.categoryIdentifier == NudgeCategory.evening }.count == 1)
    #expect(repsDoneIncomplete.first?.body.contains("Stretch") == true)

    // 4. Day complete -> 0 nudges at all (no rep nudges, no 20:30)
    let allDone = NudgeScheduler.buildSchedule(
        settings: settings,
        now: wedMorning,
        timeZone: tz,
        remainingReps: RemainingRepsByBlock(legs: 0, core: 0, upper: 0),
        missingMusts: [],
        isDayComplete: true
    )
    #expect(allDone.isEmpty)
}

@Test("NudgeScheduler: handles DST spring-forward and fall-back days cleanly")
func nudgeSchedulerDST() {
    let tz = TimeZone(identifier: "Europe/Berlin")!
    // Include Sunday (7) so DST transition days run full schedule
    let settings = UserSettingsValue(
        workDays: [1, 2, 3, 4, 5, 6, 7],
        workStart: "01:00",
        workEnd: "05:00",
        nudgeInterval: 60
    )

    // Spring forward in Berlin: Sunday 2026-03-29 (02:00 -> 03:00, 23-hour day)
    let springNow = makeLocalDate(year: 2026, month: 3, day: 29, hour: 0, minute: 30, timeZone: tz)
    let springNudges = NudgeScheduler.buildSchedule(
        settings: settings,
        now: springNow,
        timeZone: tz,
        remainingReps: RemainingRepsByBlock(legs: 100, core: 100, upper: 100),
        missingMusts: [.move],
        isDayComplete: false
    )
    let springReps = springNudges.filter { $0.categoryIdentifier == NudgeCategory.reps }
    let springEvening = springNudges.filter { $0.categoryIdentifier == NudgeCategory.evening }
    // Elapsed hours from 01:00 CET to 05:00 CEST is 3 hours -> 01:00, 03:00, 04:00, 05:00 (4 slots spaced 60m elapsed)
    #expect(springReps.count == 4)
    for i in 1..<springReps.count {
        #expect(Int(springReps[i].fireDate.timeIntervalSince(springReps[i - 1].fireDate)) == 3600)
    }
    #expect(springEvening.count == 1)
    #expect(springEvening[0].fireDate == makeLocalDate(year: 2026, month: 3, day: 29, hour: 20, minute: 30, timeZone: tz))

    // Fall back in Berlin: Sunday 2026-10-25 (03:00 -> 02:00, 25-hour day)
    let fallNow = makeLocalDate(year: 2026, month: 10, day: 25, hour: 0, minute: 30, timeZone: tz)
    let fallNudges = NudgeScheduler.buildSchedule(
        settings: settings,
        now: fallNow,
        timeZone: tz,
        remainingReps: RemainingRepsByBlock(legs: 100, core: 100, upper: 100),
        missingMusts: [.move],
        isDayComplete: false
    )
    let fallReps = fallNudges.filter { $0.categoryIdentifier == NudgeCategory.reps }
    let fallEvening = fallNudges.filter { $0.categoryIdentifier == NudgeCategory.evening }
    // Elapsed hours from 01:00 CEST to 05:00 CET is 5 hours -> 6 slots spaced 60m elapsed
    #expect(fallReps.count == 6)
    for i in 1..<fallReps.count {
        #expect(Int(fallReps[i].fireDate.timeIntervalSince(fallReps[i - 1].fireDate)) == 3600)
    }
    #expect(fallEvening.count == 1)
    #expect(fallEvening[0].fireDate == makeLocalDate(year: 2026, month: 10, day: 25, hour: 20, minute: 30, timeZone: tz))
}

@Test("NotificationQuickLogHandler logs +10 to first incomplete block")
func notificationQuickLogTargetsFirstIncompleteBlock() throws {
    let container = try PersistenceContainer.makeContainer(inMemory: true)
    let context = ModelContext(container)
    let tz = TimeZone(identifier: "Europe/Berlin")!
    let now = makeLocalDate(year: 2026, month: 12, day: 23, hour: 12, minute: 0, timeZone: tz)

    context.insert(RepEntryRecord(
        localDate: "2026-12-23",
        timezone: tz.identifier,
        block: .legs,
        exerciseId: "repdb:bodyweight-squat",
        reps: 100,
        occurredAt: now,
        device: "iphone",
        syncState: .pending
    ))
    try context.save()

    let res1 = try NotificationQuickLogHandler.logTenRepsToFirstIncompleteBlock(
        modelContainer: container,
        now: now,
        timeZone: tz
    )
    #expect(res1?.block == .core)
    #expect(res1?.repsAdded == 10)
    #expect(res1?.remaining.core == 90)
}

// MARK: - M2c Offline Sync Retry & Server Dedupe Test

private actor MockDroppingResponseServer: ThreeMustsTransport {
    private(set) var storedEventIds: Set<String> = []
    private(set) var serverCursor: Int = 0
    private(set) var syncCalls: Int = 0
    private var shouldDropFirstResponse = true

    func login(email: String, password: String, deviceName: String) async throws -> StoredSession {
        StoredSession(accessToken: "a", refreshToken: "r", userId: "u", name: "n", email: email, timezone: "Europe/Berlin")
    }

    func createDeviceToken(deviceName: String) async throws -> StoredSession {
        StoredSession(accessToken: "wa", refreshToken: "wr", userId: "u", name: "n", email: emailFromMock, timezone: "Europe/Berlin")
    }
    private let emailFromMock = "dev@3musts.local"

    func sync(cursor: Int, changes: [Components.Schemas.SyncChange]) async throws -> Components.Schemas.SyncResponse {
        syncCalls += 1
        for change in changes {
            switch change {
            case .RepEntryChange(let item):
                if storedEventIds.insert(item.id).inserted {
                    serverCursor += 1
                }
            case .StretchSessionChange(let item):
                if storedEventIds.insert(item.id).inserted {
                    serverCursor += 1
                }
            case .MeditationSessionChange(let item):
                if storedEventIds.insert(item.id).inserted {
                    serverCursor += 1
                }
            case .DeleteChange:
                break
            }
        }

        if shouldDropFirstResponse {
            shouldDropFirstResponse = false
            throw APIError.network("Simulated connection drop after server commit")
        }

        return Components.Schemas.SyncResponse(
            cursor: serverCursor,
            changes: [],
            hasMore: false,
            rejected: []
        )
    }

    func fetchPlans(from: String, to: String, today: String) async throws -> [Components.Schemas.DailyPlan] { [] }
    func fetchPlanAlternatives(date: String, block: Block, standingOnly: Bool, today: String) async throws -> [String] { [] }
    func swapPlanExercise(date: String, block: Block, exerciseId: String?, standingOnly: Bool, today: String) async throws -> Components.Schemas.SwapResponse {
        fatalError("unused")
    }
    func fetchCatalogue(ifNoneMatch: String?) async throws -> (payload: CataloguePayload, data: Data, etag: String?)? { nil }
    func fetchSettings() async throws -> Components.Schemas.UserSettings {
        fatalError("unused")
    }
    func updateSettings(_ patch: Components.Schemas.UserSettingsPatch) async throws -> Components.Schemas.UserSettings {
        fatalError("unused")
    }
    func fetchStatsSummary(today: String) async throws -> Components.Schemas.StatsSummaryResponse {
        fatalError("unused")
    }
    func fetchStatsDays(from: String, to: String) async throws -> [Components.Schemas.DayStatus] { [] }
    func listSessions() async throws -> [Components.Schemas.SessionInfo] { [] }
    func revokeSession(id: String) async throws {}
    func logout() async throws {}
    func downloadMedia(relativePath: String) async throws -> Data { Data() }
    func lookupInvite(code: String) async throws -> InvitePreviewValue { fatalError("unused") }
    func acceptInvite(code: String, name: String, password: String, timezone: String, deviceName: String) async throws -> StoredSession { fatalError("unused") }
    func listInvites() async throws -> InviteListValue { InviteListValue(invites: [], testflightURL: nil) }
    func createInvite(email: String, role: String) async throws -> CreatedInviteValue { fatalError("unused") }
    func revokeInvite(code: String) async throws {}
}

@Test("Offline sync retry after lost response dedupes 6 events cleanly and advances cursor")
func offlineSyncLostResponseRetryDedupes() async throws {
    let container = try PersistenceContainer.makeContainer(inMemory: true)
    let context = ModelContext(container)
    let now = Date()

    for i in 0..<6 {
        context.insert(RepEntryRecord(
            localDate: "2026-12-23",
            timezone: "Europe/Berlin",
            block: Block.allCases[i % 3],
            exerciseId: "repdb:bodyweight-squat",
            reps: 10 + i,
            occurredAt: now.addingTimeInterval(TimeInterval(i)),
            device: "iphone",
            syncState: .pending
        ))
    }
    try context.save()

    let server = MockDroppingResponseServer()
    let engine = SyncEngine(modelContainer: container, transport: server)

    // Attempt 1: server applies all 6 events, then response drops mid-request
    do {
        _ = try await engine.sync(today: "2026-12-23")
        Issue.record("Expected first sync attempt to throw simulated network error")
    } catch {
        // expected
    }

    let pendingStatus = SyncState.pending.rawValue
    let stillPendingAfterDrop = try context.fetchCount(FetchDescriptor<RepEntryRecord>(
        predicate: #Predicate { $0.syncStateRaw == pendingStatus }
    ))
    #expect(stillPendingAfterDrop == 6)

    // Attempt 2: retry sends the exact same 6 IDs; server dedupes and returns cursor = 6
    let retryOutcome = try await engine.sync(today: "2026-12-23")
    #expect(retryOutcome.syncedCount == 6)

    let allLocal = try context.fetch(FetchDescriptor<RepEntryRecord>())
    #expect(allLocal.count == 6)
    #expect(allLocal.allSatisfy { $0.syncState == .synced })

    let serverCount = await server.storedEventIds.count
    let serverCursor = await server.serverCursor
    let localCursor = try context.fetch(FetchDescriptor<SyncCursorRecord>()).first?.cursor
    #expect(serverCount == 6)
    #expect(serverCursor == 6)
    #expect(localCursor == 6)
}

// MARK: - M3 Tests (Watch Forwarding, Complication Reps Left, HealthKit Exactly-Once)

@Test("Watch event forwarding preserves UUIDs and ignores duplicates across phone store and server")
func watchEventForwardingPreservesIDsAndDedupes() async throws {
    let watchContainer = try PersistenceContainer.makeContainer(inMemory: true)
    let phoneContainer = try PersistenceContainer.makeContainer(inMemory: true)
    let watchCtx = ModelContext(watchContainer)
    let phoneCtx = ModelContext(phoneContainer)

    let repId = UUID()
    let stretchId = UUID()
    let medId = UUID()
    let now = Date()

    watchCtx.insert(RepEntryRecord(
        id: repId,
        localDate: "2026-12-23",
        timezone: "Europe/Madrid",
        block: .legs,
        exerciseId: "repdb:bodyweight-squat",
        reps: 10,
        occurredAt: now,
        device: "watch",
        syncState: .pending
    ))
    watchCtx.insert(StretchSessionRecord(
        id: stretchId,
        localDate: "2026-12-23",
        timezone: "Europe/Madrid",
        setName: "A",
        activeSeconds: 540,
        startedAt: now.addingTimeInterval(-600),
        endedAt: now,
        occurredAt: now,
        device: "watch",
        syncState: .pending
    ))
    watchCtx.insert(MeditationSessionRecord(
        id: medId,
        localDate: "2026-12-23",
        timezone: "Europe/Madrid",
        practice: .breathCounting,
        seconds: 300,
        startedAt: now.addingTimeInterval(-300),
        endedAt: now,
        occurredAt: now,
        device: "watch",
        syncState: .pending
    ))
    try watchCtx.save()

    let collected = try WatchEventForwarding.collectPendingEvents(from: watchCtx)
    #expect(collected.count == 3)

    // Encode/decode across WCSession transferUserInfo format
    let dict = try WatchBridgeCodec.encodeEvents(collected)
    let decoded = WatchBridgeCodec.decodeEvents(from: dict)
    #expect(decoded?.count == 3)

    // First ingest into iPhone store
    let firstApplied = try WatchEventForwarding.ingestForwardedEvents(decoded!, into: phoneCtx)
    #expect(firstApplied == 3)

    // Duplicate delivery on iPhone must be ignored
    let secondApplied = try WatchEventForwarding.ingestForwardedEvents(decoded!, into: phoneCtx)
    #expect(secondApplied == 0)

    let phoneReps = try phoneCtx.fetch(FetchDescriptor<RepEntryRecord>())
    let phoneStretches = try phoneCtx.fetch(FetchDescriptor<StretchSessionRecord>())
    let phoneMeds = try phoneCtx.fetch(FetchDescriptor<MeditationSessionRecord>())
    #expect(phoneReps.count == 1)
    #expect(phoneReps.first?.id == repId)
    #expect(phoneReps.first?.device == "watch")
    #expect(phoneStretches.first?.id == stretchId)
    #expect(phoneStretches.first?.healthWritten == true) // Watch owns HealthKit write for Watch sessions
    #expect(phoneMeds.first?.id == medId)
    #expect(phoneMeds.first?.healthWritten == true)

    // Phone syncs forwarded events to server; then Watch also syncs same IDs -> server dedupes
    let server = MockDroppingResponseServer()
    // Advance past simulated drop with empty sync, or allow first sync to throw then retry
    let phoneEngine = SyncEngine(modelContainer: phoneContainer, transport: server)
    _ = try? await phoneEngine.sync(today: "2026-12-23")
    let phoneRetry = try await phoneEngine.sync(today: "2026-12-23")
    #expect(phoneRetry.syncedCount == 3)

    let watchEngine = SyncEngine(modelContainer: watchContainer, transport: server, shouldDownloadMedia: false)
    _ = try await watchEngine.sync(today: "2026-12-23")

    let serverStoredCount = await server.storedEventIds.count
    #expect(serverStoredCount == 3)
}

@Test("Complication reps-left calculation respects per-block cap without overflow carryover")
func complicationRepsLeftComputation() {
    // 100/100 legs, 45/100 core, 0/100 upper -> 155 reps left
    let eval1 = DayRules.evaluateDay(
        localDate: "2026-12-23",
        targets: DayTargets(stretchSeconds: 540, meditateSeconds: 300, moveReps: 100),
        repEntries: [
            RepEventInput(localDate: "2026-12-23", block: .legs, exerciseId: "repdb:bodyweight-squat", reps: 100),
            RepEventInput(localDate: "2026-12-23", block: .core, exerciseId: "repdb:dead-bug", reps: 45)
        ],
        stretchSessions: [],
        meditationSessions: []
    )
    let snap1 = WidgetSnapshotLoader.fromEvaluation(eval1, isSignedIn: true)
    #expect(snap1.effectiveRepsDone == 145)
    #expect(snap1.repsLeftToday == 155)
    #expect(snap1.firstIncompleteBlock == .core)

    // Overflow in legs (140/100) must NOT reduce upper's remaining reps (100 left)
    let eval2 = DayRules.evaluateDay(
        localDate: "2026-12-23",
        targets: DayTargets(stretchSeconds: 540, meditateSeconds: 300, moveReps: 100),
        repEntries: [
            RepEventInput(localDate: "2026-12-23", block: .legs, exerciseId: "repdb:bodyweight-squat", reps: 140),
            RepEventInput(localDate: "2026-12-23", block: .core, exerciseId: "repdb:dead-bug", reps: 100),
            RepEventInput(localDate: "2026-12-23", block: .upper, exerciseId: "repdb:push-up", reps: 50)
        ],
        stretchSessions: [],
        meditationSessions: []
    )
    let snap2 = WidgetSnapshotLoader.fromEvaluation(eval2, isSignedIn: true)
    #expect(snap2.effectiveRepsDone == 250)
    #expect(snap2.repsLeftToday == 50)
    #expect(snap2.firstIncompleteBlock == .upper)

    // All blocks complete -> 0 reps left
    let eval3 = DayRules.evaluateDay(
        localDate: "2026-12-23",
        targets: DayTargets(stretchSeconds: 540, meditateSeconds: 300, moveReps: 100),
        repEntries: [
            RepEventInput(localDate: "2026-12-23", block: .legs, exerciseId: "repdb:bodyweight-squat", reps: 100),
            RepEventInput(localDate: "2026-12-23", block: .core, exerciseId: "repdb:dead-bug", reps: 100),
            RepEventInput(localDate: "2026-12-23", block: .upper, exerciseId: "repdb:push-up", reps: 100)
        ],
        stretchSessions: [],
        meditationSessions: []
    )
    let snap3 = WidgetSnapshotLoader.fromEvaluation(eval3, isSignedIn: true)
    #expect(snap3.effectiveRepsDone == 300)
    #expect(snap3.repsLeftToday == 0)
    #expect(snap3.firstIncompleteBlock == nil)
}

private actor MockHealthKitWriter: HealthKitWriting {
    private(set) var mindfulWrites: [(start: Date, end: Date)] = []
    private(set) var stretchWrites: [(start: Date, end: Date, activeSeconds: Int)] = []

    func requestAuthorization() async throws -> Bool { true }

    func writeMindfulSession(start: Date, end: Date) async throws {
        mindfulWrites.append((start, end))
    }

    func writeFlexibilityWorkout(start: Date, end: Date, activeSeconds: Int) async throws {
        stretchWrites.append((start, end, activeSeconds))
    }
}

@Test("HealthExportCoordinator writes each stretch and meditation session at most once")
func healthExportExactlyOnceGuard() async throws {
    let container = try PersistenceContainer.makeContainer(inMemory: true)
    let context = ModelContext(container)
    let now = Date()
    let stretchId = UUID()
    let medId = UUID()

    context.insert(StretchSessionRecord(
        id: stretchId,
        localDate: "2026-12-23",
        timezone: "Europe/Madrid",
        setName: "A",
        activeSeconds: 560,
        startedAt: now.addingTimeInterval(-600),
        endedAt: now,
        device: "iphone"
    ))
    context.insert(MeditationSessionRecord(
        id: medId,
        localDate: "2026-12-23",
        timezone: "Europe/Madrid",
        practice: .breathObservation,
        seconds: 300,
        startedAt: now.addingTimeInterval(-300),
        endedAt: now,
        device: "iphone"
    ))
    try context.save()

    let mockWriter = MockHealthKitWriter()
    let coordinator = HealthExportCoordinator(modelContainer: container, writer: mockWriter)

    // Disabled -> 0 writes
    let skipped = await coordinator.exportStretchIfNeeded(sessionId: stretchId, enabled: false)
    #expect(skipped == false)
    #expect(await mockWriter.stretchWrites.count == 0)

    // Enabled -> writes once, second call is a no-op
    let firstStretch = await coordinator.exportStretchIfNeeded(sessionId: stretchId, enabled: true)
    let secondStretch = await coordinator.exportStretchIfNeeded(sessionId: stretchId, enabled: true)
    #expect(firstStretch == true)
    #expect(secondStretch == false)
    #expect(await mockWriter.stretchWrites.count == 1)

    let firstMed = await coordinator.exportMeditationIfNeeded(sessionId: medId, enabled: true)
    let secondMed = await coordinator.exportMeditationIfNeeded(sessionId: medId, enabled: true)
    #expect(firstMed == true)
    #expect(secondMed == false)
    #expect(await mockWriter.mindfulWrites.count == 1)

    let savedStretch = try context.fetch(FetchDescriptor<StretchSessionRecord>(predicate: #Predicate { $0.id == stretchId })).first
    let savedMed = try context.fetch(FetchDescriptor<MeditationSessionRecord>(predicate: #Predicate { $0.id == medId })).first
    #expect(savedStretch?.healthWritten == true)
    #expect(savedMed?.healthWritten == true)
}

@Test("InviteCodeParser extracts codes from universal links, custom scheme URLs, and raw codes")
func inviteCodeParserExtractsCodes() {
    #expect(InviteCodeParser.extractCode(from: "ABCDEFGH234567ABCDEFGH2345") == "ABCDEFGH234567ABCDEFGH2345")
    #expect(InviteCodeParser.extractCode(from: "  https://3musts.opinasdeque.es/invite/ABCDEFGH234567ABCDEFGH2345  ") == "ABCDEFGH234567ABCDEFGH2345")
    #expect(InviteCodeParser.extractCode(from: "http://localhost:8088/invite/MYCODE123/?foo=bar") == "MYCODE123")
    #expect(InviteCodeParser.extractCode(from: "threemusts://invite/MYCODE123") == "MYCODE123")
    #expect(InviteCodeParser.extractCode(from: "3musts.opinasdeque.es/invite/MYCODE123") == "MYCODE123")
    #expect(InviteCodeParser.extractCode(from: URL(string: "threemusts://invite/CODE999")!) == "CODE999")
    #expect(InviteCodeParser.extractCode(from: URL(string: "https://3musts.opinasdeque.es/invite/CODE888")!) == "CODE888")
    #expect(InviteCodeParser.extractCode(from: URL(string: "https://3musts.opinasdeque.es/privacy")!) == nil)
    #expect(InviteCodeParser.extractCode(from: "   ") == nil)
    #expect(InviteCodeParser.extractCode(from: "two words") == nil)
}

@Test("StoredSession resolvedRole uses persisted role or falls back to JWT claim")
func storedSessionResolvedRole() {
    let explicitAdmin = StoredSession(
        accessToken: "invalid",
        refreshToken: "r",
        userId: "u",
        name: "Admin",
        email: "a@example.com",
        timezone: "UTC",
        role: "admin"
    )
    #expect(explicitAdmin.resolvedRole == "admin")

    // JWT payload {"sub":"u","sid":"s","role":"admin"} -> eyJzdWIiOiJ1Iiwic2lkIjoicyIsInJvbGUiOiJhZG1pbiJ9
    let jwtAdmin = StoredSession(
        accessToken: "header.eyJzdWIiOiJ1Iiwic2lkIjoicyIsInJvbGUiOiJhZG1pbiJ9.sig",
        refreshToken: "r",
        userId: "u",
        name: "Admin",
        email: "a@example.com",
        timezone: "UTC",
        role: nil
    )
    #expect(jwtAdmin.resolvedRole == "admin")
}
