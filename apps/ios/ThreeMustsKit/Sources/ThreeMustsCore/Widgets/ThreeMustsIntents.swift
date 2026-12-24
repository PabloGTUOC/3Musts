import Foundation
import SwiftData

#if canImport(AppIntents)
import AppIntents
#endif

#if canImport(WidgetKit)
import WidgetKit
#endif

#if canImport(AppIntents)

@available(iOS 18.0, watchOS 11.0, macOS 14.0, *)
public enum BlockAppEnum: String, AppEnum, Sendable {
    case legs
    case core
    case upper

    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Exercise Block"

    public static let caseDisplayRepresentations: [BlockAppEnum: DisplayRepresentation] = [
        .legs: DisplayRepresentation(title: "Legs"),
        .core: DisplayRepresentation(title: "Core"),
        .upper: DisplayRepresentation(title: "Upper")
    ]

    public var domainBlock: Block {
        switch self {
        case .legs: return .legs
        case .core: return .core
        case .upper: return .upper
        }
    }

    public init(block: Block) {
        switch block {
        case .legs: self = .legs
        case .core: self = .core
        case .upper: self = .upper
        }
    }
}

@available(iOS 18.0, watchOS 11.0, macOS 14.0, *)
public enum ControlBlockSelection: String, AppEnum, Sendable {
    case nextIncomplete
    case legs
    case core
    case upper

    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Block"

    public static let caseDisplayRepresentations: [ControlBlockSelection: DisplayRepresentation] = [
        .nextIncomplete: DisplayRepresentation(title: "Next Incomplete"),
        .legs: DisplayRepresentation(title: "Legs"),
        .core: DisplayRepresentation(title: "Core"),
        .upper: DisplayRepresentation(title: "Upper")
    ]

    public var fixedBlock: Block? {
        switch self {
        case .nextIncomplete: return nil
        case .legs: return .legs
        case .core: return .core
        case .upper: return .upper
        }
    }
}

/// Logs reps into the App Group SwiftData store and triggers a background sync when possible.
@available(iOS 18.0, watchOS 11.0, macOS 14.0, *)
public struct AddRepsIntent: AppIntent {
    public static let title: LocalizedStringResource = "Add Reps"
    public static let description = IntentDescription("Log reps to one of today's Move blocks in 3Musts.")
    public static let openAppWhenRun: Bool = false

    @Parameter(title: "Block")
    public var block: BlockAppEnum?

    @Parameter(title: "Reps", default: 10, inclusiveRange: (1, 1000))
    public var reps: Int

    public init() {}

    public init(block: BlockAppEnum?, reps: Int = 10) {
        self.block = block
        self.reps = reps
    }

    public func perform() async throws -> some IntentResult & ProvidesDialog {
        let result = try await IntentRepLogger.logReps(block: block?.domainBlock, reps: reps)
        return .result(dialog: IntentDialog(stringLiteral: result.dialogMessage))
    }
}

/// Configurable Control Center button (defaults to the first block still under target).
@available(iOS 18.0, watchOS 11.0, macOS 14.0, *)
public struct ControlAddTenRepsIntent: AppIntent {
    public static let title: LocalizedStringResource = "Log +10 Reps"
    public static let description = IntentDescription("Logs +10 reps to the chosen block or the first incomplete block.")
    public static let openAppWhenRun: Bool = false

    @Parameter(title: "Block", default: .nextIncomplete)
    public var target: ControlBlockSelection

    public init() {}

    public init(target: ControlBlockSelection) {
        self.target = target
    }

    public func perform() async throws -> some IntentResult & ProvidesDialog {
        let result = try await IntentRepLogger.logReps(block: target.fixedBlock, reps: 10)
        return .result(dialog: IntentDialog(stringLiteral: result.dialogMessage))
    }
}

#if os(iOS) || os(watchOS)
@available(iOS 18.0, watchOS 11.0, *)
public struct ThreeMustsShortcuts: AppShortcutsProvider {
    public static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddRepsIntent(),
            phrases: [
                "Add \(\.$block) reps in \(.applicationName)",
                "Log \(\.$block) reps in \(.applicationName)",
                "Add reps in \(.applicationName)"
            ],
            shortTitle: "Add Reps",
            systemImageName: "figure.strengthtraining.functional"
        )
    }
}
#endif

// MARK: - Shared Intent Execution Helper

public enum IntentRepLogger {
    public struct Outcome: Sendable, Equatable {
        public let block: Block
        public let reps: Int
        public let newBlockTotal: Int
        public let targetReps: Int
        public let dialogMessage: String
    }

    public static func logReps(
        block: Block?,
        reps: Int,
        modelContainer: ModelContainer? = nil,
        now: Date = Date(),
        timeZone: TimeZone = .current,
        syncWhenPossible: Bool = true
    ) async throws -> Outcome {
        let clampedReps = max(1, min(1000, reps))
        let container = try modelContainer ?? PersistenceContainer.makeContainer()
        let context = ModelContext(container)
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

        let targets = todayPlan?.targets ?? DayTargets()
        let repsToday = try context.fetch(FetchDescriptor<RepEntryRecord>(
            predicate: #Predicate { $0.localDate == today }
        ))
        let stretchToday = try context.fetch(FetchDescriptor<StretchSessionRecord>(
            predicate: #Predicate { $0.localDate == today }
        ))
        let medToday = try context.fetch(FetchDescriptor<MeditationSessionRecord>(
            predicate: #Predicate { $0.localDate == today }
        ))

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

        let resolvedBlock = block
            ?? Block.allCases.first { eval.move.reps(for: $0) < targets.moveReps }
            ?? .legs

        let exerciseId: String
        if let todayPlan {
            exerciseId = todayPlan.exerciseId(for: resolvedBlock)
        } else {
            switch resolvedBlock {
            case .legs: exerciseId = "repdb:bodyweight-squat"
            case .core: exerciseId = "repdb:dead-bug"
            case .upper: exerciseId = "repdb:push-up"
            }
        }

        let entry = RepEntryRecord(
            localDate: today,
            timezone: timeZone.identifier,
            block: resolvedBlock,
            exerciseId: exerciseId,
            reps: clampedReps,
            occurredAt: now,
            device: SyncEngine.defaultDeviceName,
            syncState: .pending
        )
        context.insert(entry)
        try context.save()

        #if canImport(WidgetKit) && (os(iOS) || os(watchOS))
        WidgetCenter.shared.reloadAllTimelines()
        #if os(iOS)
        ControlCenter.shared.reloadAllControls()
        #endif
        #endif

        if syncWhenPossible {
            let keychain = KeychainSessionStore()
            if keychain.load() != nil {
                let api = APIService(baseURL: AppGroupConfig.activeBaseURL(), sessionStore: keychain)
                let engine = SyncEngine(modelContainer: container, transport: api)
                _ = try? await engine.sync(today: today)
            }
        }

        let newTotal = eval.move.reps(for: resolvedBlock) + clampedReps
        let lang = AppGroupConfig.appLanguage
        return Outcome(
            block: resolvedBlock,
            reps: clampedReps,
            newBlockTotal: newTotal,
            targetReps: targets.moveReps,
            dialogMessage: L10n.format(
                "Logged +%lld %@ reps (%lld/%lld).",
                language: lang,
                clampedReps,
                resolvedBlock.displayName(language: lang),
                newTotal,
                targets.moveReps
            )
        )
    }
}
#endif
