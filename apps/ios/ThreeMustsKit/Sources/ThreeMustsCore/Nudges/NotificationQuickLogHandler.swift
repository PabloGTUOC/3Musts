import Foundation
import SwiftData

public struct QuickLogResult: Sendable, Equatable {
    public var block: Block
    public var repsAdded: Int
    public var localDate: String
    public var remaining: RemainingRepsByBlock
    public var isDayComplete: Bool

    public init(
        block: Block,
        repsAdded: Int,
        localDate: String,
        remaining: RemainingRepsByBlock,
        isDayComplete: Bool
    ) {
        self.block = block
        self.repsAdded = repsAdded
        self.localDate = localDate
        self.remaining = remaining
        self.isDayComplete = isDayComplete
    }
}

/// Logs +10 reps to the first incomplete block directly against the App Group SwiftData store.
public enum NotificationQuickLogHandler {
    @discardableResult
    public static func logTenRepsToFirstIncompleteBlock(
        modelContainer: ModelContainer,
        now: Date = Date(),
        timeZone: TimeZone = .current,
        device: String = SyncEngine.deviceName
    ) throws -> QuickLogResult? {
        let context = ModelContext(modelContainer)
        let today = DateCutoff.localDateString(for: now, timeZone: timeZone)

        let allPlans = try context.fetch(FetchDescriptor<CachedPlanRecord>(
            sortBy: [SortDescriptor(\.localDate)]
        ))
        let todayPlan: CachedPlanRecord?
        if let exact = allPlans.first(where: { $0.localDate == today }) {
            todayPlan = exact
        } else if !allPlans.isEmpty {
            let delta = DateCutoff.daysBetween(allPlans[0].localDate, today)
            let idx = ((delta % allPlans.count) + allPlans.count) % allPlans.count
            todayPlan = allPlans[idx]
        } else {
            todayPlan = nil
        }

        let repsToday = try context.fetch(FetchDescriptor<RepEntryRecord>(
            predicate: #Predicate { $0.localDate == today }
        ))
        let stretchToday = try context.fetch(FetchDescriptor<StretchSessionRecord>(
            predicate: #Predicate { $0.localDate == today }
        ))
        let medToday = try context.fetch(FetchDescriptor<MeditationSessionRecord>(
            predicate: #Predicate { $0.localDate == today }
        ))

        let targets = todayPlan?.targets ?? DayTargets()
        let before = DayRules.evaluateDay(
            localDate: today,
            targets: targets,
            repEntries: repsToday.map {
                RepEventInput(localDate: $0.localDate, block: $0.block, exerciseId: $0.exerciseId, reps: $0.reps, isDeleted: $0.deletedAt != nil)
            },
            stretchSessions: stretchToday.map {
                StretchEventInput(localDate: $0.localDate, activeSeconds: $0.activeSeconds, isDeleted: $0.deletedAt != nil)
            },
            meditationSessions: medToday.map {
                MeditationEventInput(localDate: $0.localDate, seconds: $0.seconds, isDeleted: $0.deletedAt != nil)
            }
        )

        guard let targetBlock = Block.allCases.first(where: { before.move.reps(for: $0) < targets.moveReps }) else {
            return nil
        }

        let exerciseId: String
        if let plan = todayPlan {
            exerciseId = plan.exerciseId(for: targetBlock)
        } else {
            switch targetBlock {
            case .legs: exerciseId = "repdb:bodyweight-squat"
            case .core: exerciseId = "repdb:dead-bug"
            case .upper: exerciseId = "repdb:push-up"
            }
        }

        let entry = RepEntryRecord(
            localDate: today,
            timezone: timeZone.identifier,
            block: targetBlock,
            exerciseId: exerciseId,
            reps: 10,
            occurredAt: now,
            device: device,
            syncState: .pending
        )
        context.insert(entry)
        try context.save()

        let updatedLegs = before.move.legs + (targetBlock == .legs ? 10 : 0)
        let updatedCore = before.move.core + (targetBlock == .core ? 10 : 0)
        let updatedUpper = before.move.upper + (targetBlock == .upper ? 10 : 0)
        let remaining = RemainingRepsByBlock(
            legs: max(0, targets.moveReps - updatedLegs),
            core: max(0, targets.moveReps - updatedCore),
            upper: max(0, targets.moveReps - updatedUpper)
        )
        let moveDone = remaining.isDone
        let complete = before.stretch.done && before.meditate.done && moveDone

        return QuickLogResult(
            block: targetBlock,
            repsAdded: 10,
            localDate: today,
            remaining: remaining,
            isDayComplete: complete
        )
    }
}
