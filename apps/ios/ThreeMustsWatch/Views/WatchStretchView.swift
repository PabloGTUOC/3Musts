import HealthKit
import SwiftUI
import ThreeMustsKit

@MainActor
@Observable
final class WatchStretchSessionController: NSObject, HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    enum Phase {
        case idle
        case active
        case completed
    }

    private(set) var phase: Phase = .idle
    private(set) var currentSegmentIndex = 0
    private(set) var timer = ActiveIntervalTimer()
    private(set) var finalActiveSeconds = 0

    private var currentSegmentActiveBeforePause: TimeInterval = 0
    private var currentSegmentActiveStart: Date?
    private var timeline: StretchTimeline?
    private var workoutSession: HKWorkoutSession?
    private var workoutBuilder: HKLiveWorkoutBuilder?
    private var loggedOnce = false
    private var appleHealthEnabled = false
    private var onComplete: ((Int, Date, Date, Bool) -> Void)?

    func start(
        timeline: StretchTimeline,
        appleHealthEnabled: Bool,
        onComplete: @escaping (Int, Date, Date, Bool) -> Void
    ) {
        self.timeline = timeline
        self.appleHealthEnabled = appleHealthEnabled
        self.onComplete = onComplete
        self.currentSegmentIndex = 0
        self.currentSegmentActiveBeforePause = 0
        self.loggedOnce = false

        let now = Date()
        self.timer = ActiveIntervalTimer()
        self.timer.start(at: now)
        self.currentSegmentActiveStart = now
        self.phase = .active

        startWorkoutSessionIfSupported(at: now)
        WatchHaptics.start()
    }

    func segmentElapsed(at now: Date) -> TimeInterval {
        var total = currentSegmentActiveBeforePause
        if !timer.isPaused, let start = currentSegmentActiveStart {
            total += max(0, now.timeIntervalSince(start))
        }
        return total
    }

    func togglePause(at now: Date = Date()) {
        if timer.isPaused {
            timer.resume(at: now)
            currentSegmentActiveStart = now
            workoutSession?.resume()
        } else {
            if let start = currentSegmentActiveStart {
                currentSegmentActiveBeforePause += max(0, now.timeIntervalSince(start))
                currentSegmentActiveStart = nil
            }
            timer.pause(at: now)
            workoutSession?.pause()
        }
        WatchHaptics.click()
    }

    func advanceSegment(at now: Date = Date()) {
        guard let timeline, phase == .active else { return }
        if currentSegmentIndex + 1 < timeline.segments.count {
            currentSegmentIndex += 1
            currentSegmentActiveBeforePause = 0
            currentSegmentActiveStart = timer.isPaused ? nil : now
            WatchHaptics.stepChange()
        } else {
            finish(completedAll: true, at: now)
        }
    }

    func finish(completedAll: Bool, at now: Date = Date()) {
        guard phase == .active else { return }
        let activeSecs = Int(timer.elapsedActiveSeconds(at: now).rounded(.down))
        finalActiveSeconds = activeSecs
        let startDate = timer.startedAt ?? now

        if completedAll && activeSecs >= 30 {
            WatchHaptics.success()
        } else {
            WatchHaptics.click()
        }

        endWorkoutSession(at: now, saveToHealth: appleHealthEnabled && activeSecs >= 30) { [weak self] savedToHealth in
            guard let self else { return }
            if !self.loggedOnce && activeSecs >= 30 {
                self.loggedOnce = true
                self.onComplete?(activeSecs, startDate, now, savedToHealth)
            }
        }

        phase = completedAll ? .completed : .idle
    }

    func resetToIdle() {
        phase = .idle
    }

    // MARK: - HKWorkoutSession

    private func startWorkoutSessionIfSupported(at startDate: Date) {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let store = HKHealthStore()
        let config = HKWorkoutConfiguration()
        config.activityType = .flexibility
        config.locationType = .indoor

        do {
            let session = try HKWorkoutSession(healthStore: store, configuration: config)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
            session.delegate = self
            builder.delegate = self
            self.workoutSession = session
            self.workoutBuilder = builder
            session.startActivity(with: startDate)
            builder.beginCollection(withStart: startDate) { _, _ in }
        } catch {
            // Simulator or unavailable HealthKit falls back gracefully to Date-based timer
        }
    }

    private func endWorkoutSession(
        at endDate: Date,
        saveToHealth: Bool,
        completion: @escaping @MainActor (Bool) -> Void
    ) {
        guard let session = workoutSession, let builder = workoutBuilder else {
            completion(false)
            return
        }
        workoutSession = nil
        workoutBuilder = nil
        session.end()

        guard saveToHealth else {
            builder.discardWorkout()
            completion(false)
            return
        }

        builder.endCollection(withEnd: endDate) { _, _ in
            builder.finishWorkout { workout, _ in
                Task { @MainActor in
                    completion(workout != nil)
                }
            }
        }
    }

    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {}

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {}

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}

// MARK: - Watch Stretch View

struct WatchStretchView: View {
    @Environment(AppStore.self) private var store
    @State private var controller = WatchStretchSessionController()

    var body: some View {
        let timeline = store.todayStretchTimeline()

        ZStack {
            Color.black.ignoresSafeArea()

            switch controller.phase {
            case .idle:
                idleView(timeline: timeline)
            case .active:
                if let timeline, !timeline.segments.isEmpty {
                    activeView(timeline: timeline)
                } else {
                    idleView(timeline: nil)
                }
            case .completed:
                summaryView(timeline: timeline)
            }
        }
    }

    private func idleView(timeline: StretchTimeline?) -> some View {
        let setName = store.todayStretchSetName()
        let done = store.evaluation.stretch.done

        return VStack(spacing: 10) {
            Image(systemName: done ? "checkmark.seal.fill" : Theme.Symbols.stretch)
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(Theme.Colors.stretch)

            Text("Stretch · Set \(setName)")
                .font(.system(.headline, design: .rounded, weight: .bold))
                .foregroundStyle(.white)

            Text(LocalizedStringKey(done ? "Done today · Repeat anytime" : "10 min · 9 steps"))
                .font(.system(.caption2, design: .rounded))
                .foregroundStyle(.secondary)

            if let timeline {
                Button {
                    controller.start(
                        timeline: timeline,
                        appleHealthEnabled: store.appleHealthEnabled
                    ) { activeSeconds, startedAt, endedAt, savedToHealth in
                        store.logStretchSession(
                            setName: setName,
                            activeSeconds: activeSeconds,
                            startedAt: startedAt,
                            endedAt: endedAt,
                            alreadyWrittenToHealth: savedToHealth
                        )
                    }
                } label: {
                    Text(LocalizedStringKey(done ? "Repeat" : "Start"))
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Capsule().fill(Theme.Colors.stretch))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("watch_stretch_start")
            } else {
                Text("Syncing stretch set…")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
    }

    private func activeView(timeline: StretchTimeline) -> some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { context in
            let now = context.date
            let seg = timeline.segments[min(controller.currentSegmentIndex, timeline.segments.count - 1)]
            let elapsed = controller.segmentElapsed(at: now)
            let remaining = max(0, seg.duration - elapsed)
            let displaySeconds = max(0, Int(ceil(remaining)))
            let progress = seg.duration > 0 ? min(1.0, max(0.0, elapsed / seg.duration)) : 1.0

            VStack(spacing: 6) {
                HStack {
                    Text("\(seg.stepIndex + 1)/\(timeline.totalSteps)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        controller.finish(completedAll: false, at: now)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(Color.white.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                }

                // Countdown ring
                ZStack {
                    WatchProgressRing(
                        progress: 1.0 - progress,
                        color: seg.isTransition ? Color.white.opacity(0.45) : Theme.Colors.stretch,
                        lineWidth: 7
                    )
                    .frame(width: 74, height: 74)

                    Text("\(displaySeconds)")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }

                segmentLabels(seg: seg)

                HStack(spacing: 8) {
                    Button {
                        controller.togglePause(at: now)
                    } label: {
                        Image(systemName: controller.timer.isPaused ? "play.fill" : "pause.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 44, height: 34)
                            .background(Capsule().fill(Theme.Colors.stretch))
                    }
                    .buttonStyle(.plain)

                    Button {
                        controller.advanceSegment(at: now)
                    } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 34)
                            .background(Capsule().fill(Color.white.opacity(0.16)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .onChange(of: displaySeconds) { _, newVal in
                if newVal == 0 && !controller.timer.isPaused {
                    controller.advanceSegment(at: now)
                }
            }
        }
    }

    @ViewBuilder
    private func segmentLabels(seg: StretchTimelineSegment) -> some View {
        switch seg.kind {
        case .work(_, _, let name, _, let side, let cue, _, _, _, _):
            VStack(spacing: 2) {
                Text(name)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let side {
                    Text(side.label(language: store.language))
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.Colors.stretch)
                }
                if let cue {
                    Text(cue)
                        .font(.system(size: 10, weight: .medium, design: .rounded).italic())
                        .foregroundStyle(Theme.Colors.stretch)
                        .lineLimit(1)
                }
            }
        case .transition(_, _, let nextName, _, let nextSide, _, _, _):
            VStack(spacing: 2) {
                Text("Get ready")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                Group {
                    if let nextSide {
                        Text("Next: \(nextName) (\(nextSide.label(language: store.language)))")
                    } else {
                        Text("Next: \(nextName)")
                    }
                }
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
            }
        }
    }

    private func summaryView(timeline: StretchTimeline?) -> some View {
        let secs = controller.finalActiveSeconds
        let formatted = DayRules.formattedClockDuration(secs, locale: L10n.locale(for: store.language))
        let done = secs >= store.evaluation.stretch.targetSeconds

        return VStack(spacing: 10) {
            Image(systemName: done ? "checkmark.seal.fill" : Theme.Symbols.stretch)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Theme.Colors.stretch)

            Group {
                if done {
                    Text("\(formatted) · Stretch done ✓")
                } else {
                    Text("\(formatted) active")
                }
            }
                .font(.system(.headline, design: .rounded, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

            Button {
                controller.resetToIdle()
            } label: {
                Text("Done")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(Capsule().fill(Theme.Colors.stretch))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
    }
}
