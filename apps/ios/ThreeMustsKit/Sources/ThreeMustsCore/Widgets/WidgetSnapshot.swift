import Foundation
import SwiftData

/// Pure snapshot used by iOS widgets, Watch complications, and App Intents.
public struct WidgetDaySnapshot: Sendable, Equatable {
    public var localDate: String
    public var isSignedIn: Bool
    public var stretchDone: Bool
    public var stretchProgress: Double
    public var meditateDone: Bool
    public var meditateProgress: Double
    public var moveDone: Bool
    public var moveProgress: Double
    public var mustsDone: Int
    public var legsReps: Int
    public var coreReps: Int
    public var upperReps: Int
    public var blockTargetReps: Int
    public var legsName: String
    public var coreName: String
    public var upperName: String

    public init(
        localDate: String,
        isSignedIn: Bool,
        stretchDone: Bool,
        stretchProgress: Double,
        meditateDone: Bool,
        meditateProgress: Double,
        moveDone: Bool,
        moveProgress: Double,
        mustsDone: Int,
        legsReps: Int,
        coreReps: Int,
        upperReps: Int,
        blockTargetReps: Int,
        legsName: String = "Legs",
        coreName: String = "Core",
        upperName: String = "Upper"
    ) {
        self.localDate = localDate
        self.isSignedIn = isSignedIn
        self.stretchDone = stretchDone
        self.stretchProgress = stretchProgress
        self.meditateDone = meditateDone
        self.meditateProgress = meditateProgress
        self.moveDone = moveDone
        self.moveProgress = moveProgress
        self.mustsDone = mustsDone
        self.legsReps = legsReps
        self.coreReps = coreReps
        self.upperReps = upperReps
        self.blockTargetReps = max(1, blockTargetReps)
        self.legsName = legsName
        self.coreName = coreName
        self.upperName = upperName
    }

    public var totalTargetReps: Int {
        blockTargetReps * 3
    }

    /// Over-target reps in one block never carry over to another block (README §2).
    public var effectiveRepsDone: Int {
        min(max(0, legsReps), blockTargetReps)
            + min(max(0, coreReps), blockTargetReps)
            + min(max(0, upperReps), blockTargetReps)
    }

    public var repsLeftToday: Int {
        max(0, totalTargetReps - effectiveRepsDone)
    }

    public var overallRepsProgress: Double {
        min(1.0, max(0.0, Double(effectiveRepsDone) / Double(totalTargetReps)))
    }

    public func reps(for block: Block) -> Int {
        switch block {
        case .legs: return legsReps
        case .core: return coreReps
        case .upper: return upperReps
        }
    }

    public func name(for block: Block) -> String {
        switch block {
        case .legs: return legsName
        case .core: return coreName
        case .upper: return upperName
        }
    }

    public func progress(for block: Block) -> Double {
        min(1.0, max(0.0, Double(reps(for: block)) / Double(blockTargetReps)))
    }

    public var firstIncompleteBlock: Block? {
        Block.allCases.first { reps(for: $0) < blockTargetReps }
    }

    public static let placeholder = WidgetDaySnapshot(
        localDate: "2026-12-23",
        isSignedIn: true,
        stretchDone: true,
        stretchProgress: 1.0,
        meditateDone: false,
        meditateProgress: 0.0,
        moveDone: false,
        moveProgress: 0.48,
        mustsDone: 1,
        legsReps: 100,
        coreReps: 45,
        upperReps: 0,
        blockTargetReps: 100,
        legsName: "Bodyweight Squat",
        coreName: "Dead Bug",
        upperName: "Push-up"
    )
}

public enum WidgetSnapshotLoader {
    public static func fromEvaluation(
        _ eval: DayEvaluation,
        isSignedIn: Bool,
        legsName: String = "Legs",
        coreName: String = "Core",
        upperName: String = "Upper"
    ) -> WidgetDaySnapshot {
        let stretchTarget = Double(max(1, eval.stretch.targetSeconds))
        let meditateTarget = Double(max(1, eval.meditate.targetSeconds))
        let moveTarget = Double(max(1, eval.move.targetReps))

        let stretchProgress = eval.stretch.done ? 1.0 : min(1.0, Double(eval.stretch.bestSeconds) / stretchTarget)
        let meditateProgress = eval.meditate.done ? 1.0 : min(1.0, Double(eval.meditate.bestSeconds) / meditateTarget)
        let moveProgress = eval.move.done ? 1.0 : (
            min(1.0, Double(eval.move.legs) / moveTarget)
                + min(1.0, Double(eval.move.core) / moveTarget)
                + min(1.0, Double(eval.move.upper) / moveTarget)
        ) / 3.0

        return WidgetDaySnapshot(
            localDate: eval.localDate,
            isSignedIn: isSignedIn,
            stretchDone: eval.stretch.done,
            stretchProgress: stretchProgress,
            meditateDone: eval.meditate.done,
            meditateProgress: meditateProgress,
            moveDone: eval.move.done,
            moveProgress: moveProgress,
            mustsDone: eval.mustsDone,
            legsReps: eval.move.legs,
            coreReps: eval.move.core,
            upperReps: eval.move.upper,
            blockTargetReps: eval.move.targetReps,
            legsName: legsName,
            coreName: coreName,
            upperName: upperName
        )
    }

    public static func load(
        modelContainer: ModelContainer,
        now: Date = Date(),
        timeZone: TimeZone = .current,
        isSignedIn: Bool
    ) -> WidgetDaySnapshot {
        let context = ModelContext(modelContainer)
        let today = DateCutoff.localDateString(for: now, timeZone: timeZone)

        let allPlans = (try? context.fetch(FetchDescriptor<CachedPlanRecord>(
            sortBy: [SortDescriptor(\.localDate)]
        ))) ?? []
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

        let catalogue: CataloguePayload? = {
            guard let cache = try? context.fetch(FetchDescriptor<CatalogueCacheRecord>()).first else {
                return nil
            }
            return try? JSONDecoder().decode(CataloguePayload.self, from: cache.jsonData)
        }()
        let language = (try? context.fetch(FetchDescriptor<UserSettingsRecord>()).first)?.language
            ?? (try? context.fetch(FetchDescriptor<SyncCursorRecord>()).first)?.language
            ?? AppGroupConfig.appLanguage

        func exerciseName(for block: Block) -> String {
            let fallbackId: String
            switch block {
            case .legs: fallbackId = "repdb:bodyweight-squat"
            case .core: fallbackId = "repdb:dead-bug"
            case .upper: fallbackId = "repdb:push-up"
            }
            let exId = todayPlan?.exerciseId(for: block) ?? fallbackId
            return catalogue?.exercise(id: exId)?.localizedName(language: language)
                ?? block.displayName(language: language)
        }

        let repsToday = (try? context.fetch(FetchDescriptor<RepEntryRecord>(
            predicate: #Predicate { $0.localDate == today }
        ))) ?? []
        let stretchToday = (try? context.fetch(FetchDescriptor<StretchSessionRecord>(
            predicate: #Predicate { $0.localDate == today }
        ))) ?? []
        let medToday = (try? context.fetch(FetchDescriptor<MeditationSessionRecord>(
            predicate: #Predicate { $0.localDate == today }
        ))) ?? []

        let targets = todayPlan?.targets ?? DayTargets()
        let eval = DayRules.evaluateDay(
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

        return fromEvaluation(
            eval,
            isSignedIn: isSignedIn,
            legsName: exerciseName(for: .legs),
            coreName: exerciseName(for: .core),
            upperName: exerciseName(for: .upper)
        )
    }
}
