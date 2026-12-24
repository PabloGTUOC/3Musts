import Foundation

// MARK: - Date-based Active Timer (never counts ticks)

/// Tracks elapsed active time using Date intervals, excluding paused intervals.
public struct ActiveIntervalTimer: Sendable, Equatable {
    public private(set) var startedAt: Date?
    public private(set) var accumulatedBeforePause: TimeInterval = 0
    public private(set) var activeSegmentStart: Date?
    public private(set) var isPaused: Bool = false

    public init() {}

    public mutating func start(at now: Date = Date()) {
        if startedAt == nil {
            startedAt = now
        }
        if activeSegmentStart == nil && !isPaused {
            activeSegmentStart = now
        }
    }

    public mutating func pause(at now: Date = Date()) {
        guard !isPaused else { return }
        if let segStart = activeSegmentStart {
            accumulatedBeforePause += max(0, now.timeIntervalSince(segStart))
            activeSegmentStart = nil
        }
        isPaused = true
    }

    public mutating func resume(at now: Date = Date()) {
        guard isPaused else { return }
        isPaused = false
        activeSegmentStart = now
    }

    public func elapsedActiveSeconds(at now: Date = Date()) -> TimeInterval {
        var total = accumulatedBeforePause
        if !isPaused, let segStart = activeSegmentStart {
            total += max(0, now.timeIntervalSince(segStart))
        }
        return total
    }
}

// MARK: - Stretch Timeline

public enum StretchSide: String, Sendable, Equatable {
    case left = "Left side"
    case right = "Right side"

    public func label(language: String = AppGroupConfig.appLanguage) -> String {
        L10n.string(rawValue, language: language)
    }
}

public enum StretchSegmentKind: Sendable, Equatable {
    case work(
        stepIndex: Int,
        exerciseId: String,
        name: String,
        focus: [String],
        side: StretchSide?,
        cue: String?,
        imagePaths: [String],
        instructions: [String],
        tips: [String],
        customSymbol: String?
    )
    case transition(
        nextStepIndex: Int,
        nextExerciseId: String,
        nextName: String,
        nextFocus: [String],
        nextSide: StretchSide?,
        nextImagePaths: [String],
        nextInstructions: [String],
        nextCustomSymbol: String?
    )
}

public struct StretchTimelineSegment: Identifiable, Sendable, Equatable {
    public let id: Int
    public let kind: StretchSegmentKind
    public let duration: TimeInterval

    public var isTransition: Bool {
        if case .transition = kind { return true }
        return false
    }

    public var stepIndex: Int {
        switch kind {
        case .work(let idx, _, _, _, _, _, _, _, _, _): return idx
        case .transition(let nextIdx, _, _, _, _, _, _, _): return nextIdx
        }
    }

    public var exerciseId: String {
        switch kind {
        case .work(_, let exId, _, _, _, _, _, _, _, _): return exId
        case .transition(_, let nextExId, _, _, _, _, _, _): return nextExId
        }
    }
}

public struct StretchTimeline: Sendable, Equatable {
    public let setName: String
    public let totalSteps: Int
    public let segments: [StretchTimelineSegment]
    public let minimumActiveSeconds: Int

    public init(
        setName: String,
        stretchSet: CatalogueStretchSet,
        exercisesById: [String: CatalogueExercise],
        language: String = "en"
    ) {
        self.setName = setName
        self.totalSteps = stretchSet.steps.count
        self.minimumActiveSeconds = stretchSet.minimumActiveSeconds ?? 540

        let transitionDur = TimeInterval(stretchSet.transitionSeconds ?? 5)
        var built: [StretchTimelineSegment] = []
        var segId = 0

        for (index, step) in stretchSet.steps.enumerated() {
            let exId = step.resolvedExerciseId
            let exercise = exercisesById[exId]
            let name = exercise?.localizedName(language: language)
                ?? step.id.replacingOccurrences(of: "-", with: " ").capitalized
            let images = exercise?.images.map(\.path) ?? []
            let instructions = exercise?.localizedInstructions(language: language) ?? []
            let tips = exercise?.localizedTips(language: language) ?? []
            let customSymbol = exercise?.customSymbolName
            let localizedCue = step.cue.map { L10n.string($0, language: language) }

            if index > 0 && transitionDur > 0 {
                built.append(StretchTimelineSegment(
                    id: segId,
                    kind: .transition(
                        nextStepIndex: index,
                        nextExerciseId: exId,
                        nextName: name,
                        nextFocus: step.focus,
                        nextSide: step.perSide ? .left : nil,
                        nextImagePaths: images,
                        nextInstructions: instructions,
                        nextCustomSymbol: customSymbol
                    ),
                    duration: transitionDur
                ))
                segId += 1
            }

            if step.perSide {
                built.append(StretchTimelineSegment(
                    id: segId,
                    kind: .work(
                        stepIndex: index,
                        exerciseId: exId,
                        name: name,
                        focus: step.focus,
                        side: .left,
                        cue: localizedCue,
                        imagePaths: images,
                        instructions: instructions,
                        tips: tips,
                        customSymbol: customSymbol
                    ),
                    duration: TimeInterval(step.seconds)
                ))
                segId += 1

                if transitionDur > 0 {
                    built.append(StretchTimelineSegment(
                        id: segId,
                        kind: .transition(
                            nextStepIndex: index,
                            nextExerciseId: exId,
                            nextName: name,
                            nextFocus: step.focus,
                            nextSide: .right,
                            nextImagePaths: images,
                            nextInstructions: instructions,
                            nextCustomSymbol: customSymbol
                        ),
                        duration: transitionDur
                    ))
                    segId += 1
                }

                built.append(StretchTimelineSegment(
                    id: segId,
                    kind: .work(
                        stepIndex: index,
                        exerciseId: exId,
                        name: name,
                        focus: step.focus,
                        side: .right,
                        cue: localizedCue,
                        imagePaths: images,
                        instructions: instructions,
                        tips: tips,
                        customSymbol: customSymbol
                    ),
                    duration: TimeInterval(step.seconds)
                ))
                segId += 1
            } else {
                built.append(StretchTimelineSegment(
                    id: segId,
                    kind: .work(
                        stepIndex: index,
                        exerciseId: exId,
                        name: name,
                        focus: step.focus,
                        side: nil,
                        cue: localizedCue,
                        imagePaths: images,
                        instructions: instructions,
                        tips: tips,
                        customSymbol: customSymbol
                    ),
                    duration: TimeInterval(step.seconds)
                ))
                segId += 1
            }
        }

        self.segments = built
    }

    public var totalPlannedSeconds: TimeInterval {
        segments.reduce(0) { $0 + $1.duration }
    }
}

// MARK: - Meditation Timeline

public enum BreathingPhaseKind: Sendable, Equatable {
    case inhale
    case holdIn
    case exhale
    case holdOut

    public var label: String {
        label(language: AppGroupConfig.appLanguage)
    }

    public func label(language: String) -> String {
        switch self {
        case .inhale: return L10n.string("Breathe in", language: language)
        case .holdIn: return L10n.string("Hold", language: language)
        case .exhale: return L10n.string("Breathe out", language: language)
        case .holdOut: return L10n.string("Rest", language: language)
        }
    }
}

public enum MeditationSegmentKind: Sendable, Equatable {
    case settle
    case opener(cycle: Int, totalCycles: Int, phases: CatalogueBreathingPhases)
    case main(practice: MeditationPracticeKind, areaName: String?)
    case close
}

public struct MeditationTimelineSegment: Identifiable, Sendable, Equatable {
    public let id: Int
    public let kind: MeditationSegmentKind
    public let startOffset: TimeInterval
    public let duration: TimeInterval

    public var endOffset: TimeInterval { startOffset + duration }

    public var topLabel: String {
        topLabel(language: AppGroupConfig.appLanguage, catalogue: nil)
    }

    public func topLabel(language: String, catalogue: CatalogueMeditations? = nil) -> String {
        switch kind {
        case .settle:
            return L10n.string("Settle", language: language)
        case .opener(let cycle, let totalCycles, _):
            return L10n.format("Opening breaths %lld/%lld", language: language, cycle, totalCycles)
        case .main(let practice, let areaName):
            let practiceTitle = catalogue?.practices?
                .first { $0.id == practice.rawValue }?
                .localizedName(language: language)
                ?? practice.displayName(language: language)
            if let areaName {
                let areaLabel = Self.localizedBodyScanArea(areaName, language: language, catalogue: catalogue)
                return "\(practiceTitle) · \(areaLabel)"
            }
            return practiceTitle
        case .close:
            return L10n.string("Close", language: language)
        }
    }

    public static func localizedBodyScanArea(
        _ areaId: String,
        language: String,
        catalogue: CatalogueMeditations? = nil
    ) -> String {
        let lang = L10n.normalizedLanguage(language)
        if let label = catalogue?.practices?
            .first(where: { $0.id == "body_scan" })?
            .script?[lang]?
            .areas?
            .first(where: { $0.id == areaId })?
            .label {
            return label
        }
        let key: String
        switch areaId.lowercased() {
        case "feet": key = "Feet"
        case "legs": key = "Legs"
        case "hips": key = "Hips"
        case "belly": key = "Belly"
        case "chest": key = "Chest"
        case "hands and arms": key = "Hands and arms"
        case "shoulders": key = "Shoulders"
        case "face": key = "Face"
        default: return areaId.capitalized
        }
        return L10n.string(key, language: lang)
    }
}

public struct MeditationTimeline: Sendable, Equatable {
    public static let defaultBodyScanAreas = [
        "feet", "legs", "hips", "belly", "chest", "hands and arms", "shoulders", "face"
    ]

    public let totalTargetSeconds: Int
    public let practice: MeditationPracticeKind
    public let opener: MeditationOpenerKind
    public let breathHolds: Bool
    public let segments: [MeditationTimelineSegment]
    public let dizzinessWarning: String

    public init(
        targetSeconds: Int,
        practice: MeditationPracticeKind,
        opener: MeditationOpenerKind,
        breathHolds: Bool,
        catalogue: CatalogueMeditations?,
        language: String = "en"
    ) {
        self.totalTargetSeconds = targetSeconds
        self.practice = practice
        self.opener = opener
        self.breathHolds = breathHolds
        let lang = L10n.normalizedLanguage(language)
        self.dizzinessWarning = catalogue?.warnings?[lang]
            ?? catalogue?.warnings?["en"]
            ?? catalogue?.warning
            ?? L10n.string("Return to normal breathing if you feel dizzy.", language: lang)

        let settleSeconds = catalogue?.segments?.settle?.seconds ?? 30
        let closeSeconds = catalogue?.segments?.close?.seconds ?? 30

        let openerConfig = catalogue?.openers?.first { $0.id == opener.rawValue }
        let cycles = openerConfig?.cycles ?? 4
        let phases: CatalogueBreathingPhases
        if breathHolds {
            phases = openerConfig?.phases ?? (
                opener == .box
                    ? CatalogueBreathingPhases(inhale: 4, holdIn: 4, exhale: 4, holdOut: 4)
                    : CatalogueBreathingPhases(inhale: 4, holdIn: 7, exhale: 8, holdOut: 0)
            )
        } else {
            phases = openerConfig?.noHolds?.phases ?? (
                opener == .box
                    ? CatalogueBreathingPhases(inhale: 4, holdIn: 0, exhale: 4, holdOut: 0)
                    : CatalogueBreathingPhases(inhale: 4, holdIn: 0, exhale: 8, holdOut: 0)
            )
        }

        let cycleDuration = phases.inhale + phases.holdIn + phases.exhale + phases.holdOut
        let openerSeconds = cycles * cycleDuration
        let mainSeconds = max(0, targetSeconds - settleSeconds - openerSeconds - closeSeconds)

        var built: [MeditationTimelineSegment] = []
        var offset: TimeInterval = 0
        var idx = 0

        if settleSeconds > 0 {
            built.append(MeditationTimelineSegment(
                id: idx, kind: .settle, startOffset: offset, duration: TimeInterval(settleSeconds)
            ))
            offset += TimeInterval(settleSeconds)
            idx += 1
        }

        for cycle in 1...cycles {
            built.append(MeditationTimelineSegment(
                id: idx,
                kind: .opener(cycle: cycle, totalCycles: cycles, phases: phases),
                startOffset: offset,
                duration: TimeInterval(cycleDuration)
            ))
            offset += TimeInterval(cycleDuration)
            idx += 1
        }

        if mainSeconds > 0 {
            if practice == .bodyScan {
                let areas = catalogue?.practices?.first(where: { $0.id == "body_scan" })?.areas
                    ?? Self.defaultBodyScanAreas
                let count = max(1, areas.count)
                let baseSlice = mainSeconds / count
                let remainder = mainSeconds % count
                for (areaIdx, area) in areas.enumerated() {
                    let dur = baseSlice + (areaIdx < remainder ? 1 : 0)
                    if dur > 0 {
                        built.append(MeditationTimelineSegment(
                            id: idx,
                            kind: .main(practice: practice, areaName: area),
                            startOffset: offset,
                            duration: TimeInterval(dur)
                        ))
                        offset += TimeInterval(dur)
                        idx += 1
                    }
                }
            } else {
                built.append(MeditationTimelineSegment(
                    id: idx,
                    kind: .main(practice: practice, areaName: nil),
                    startOffset: offset,
                    duration: TimeInterval(mainSeconds)
                ))
                offset += TimeInterval(mainSeconds)
                idx += 1
            }
        }

        if closeSeconds > 0 {
            built.append(MeditationTimelineSegment(
                id: idx, kind: .close, startOffset: offset, duration: TimeInterval(closeSeconds)
            ))
        }

        self.segments = built
    }

    public func segment(at elapsed: TimeInterval) -> MeditationTimelineSegment? {
        for seg in segments where elapsed < seg.endOffset {
            return seg
        }
        return segments.last
    }

    /// Returns the current breathing phase, remaining whole seconds in that phase, and target circle scale (0.55 ... 1.0).
    public static func breathingState(
        for segment: MeditationTimelineSegment,
        elapsedInSession: TimeInterval
    ) -> (phase: BreathingPhaseKind, remainingSeconds: Int, targetScale: CGFloat) {
        let localElapsed = max(0, elapsedInSession - segment.startOffset)

        switch segment.kind {
        case .opener(_, _, let phases):
            let inhale = TimeInterval(phases.inhale)
            let holdIn = TimeInterval(phases.holdIn)
            let exhale = TimeInterval(phases.exhale)
            let holdOut = TimeInterval(phases.holdOut)

            if localElapsed < inhale {
                let rem = max(1, Int(ceil(inhale - localElapsed)))
                let progress = inhale > 0 ? localElapsed / inhale : 1
                return (.inhale, rem, 0.58 + 0.42 * progress)
            }
            if localElapsed < inhale + holdIn {
                let rem = max(1, Int(ceil(inhale + holdIn - localElapsed)))
                return (.holdIn, rem, 1.0)
            }
            if localElapsed < inhale + holdIn + exhale {
                let rem = max(1, Int(ceil(inhale + holdIn + exhale - localElapsed)))
                let exElapsed = localElapsed - inhale - holdIn
                let progress = exhale > 0 ? exElapsed / exhale : 1
                return (.exhale, rem, 1.0 - 0.42 * progress)
            }
            let rem = max(1, Int(ceil(inhale + holdIn + exhale + holdOut - localElapsed)))
            return (.holdOut, rem, 0.58)

        case .settle, .main, .close:
            // Gentle 10s calm breath rhythm (5s in, 5s out)
            let cycle = localElapsed.truncatingRemainder(dividingBy: 10.0)
            if cycle < 5.0 {
                let progress = cycle / 5.0
                return (.inhale, max(1, Int(ceil(5.0 - cycle))), 0.65 + 0.25 * progress)
            } else {
                let progress = (cycle - 5.0) / 5.0
                return (.exhale, max(1, Int(ceil(10.0 - cycle))), 0.90 - 0.25 * progress)
            }
        }
    }
}
