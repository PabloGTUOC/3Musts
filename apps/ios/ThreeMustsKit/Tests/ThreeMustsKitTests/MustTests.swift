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
    func fetchCatalogue(ifNoneMatch: String?) async throws -> (payload: CataloguePayload, data: Data, etag: String?)? { nil }
    func fetchSettings() async throws -> Components.Schemas.UserSettings {
        fatalError("unused")
    }
    func fetchStatsSummary(today: String) async throws -> Components.Schemas.StatsSummaryResponse {
        fatalError("unused")
    }
    func downloadMedia(relativePath: String) async throws -> Data { Data() }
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
