import SwiftUI
import ThreeMustsKit
import UIKit

struct StretchPlayerView: View {
    let setName: String
    let timeline: StretchTimeline?
    let targetSeconds: Int
    let onFinish: (Int, Date, Date) -> Void

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var currentSegmentIndex = 0
    @State private var segmentStartedAt = Date()
    @State private var timer = ActiveIntervalTimer()
    @State private var accumulatedCompletedSegmentActiveSeconds: TimeInterval = 0
    @State private var currentSegmentActiveBeforePause: TimeInterval = 0
    @State private var currentSegmentActiveStart: Date? = Date()
    @State private var isCompleted = false
    @State private var loggedOnce = false
    @State private var finalActiveSeconds = 0

    var body: some View {
        ZStack {
            Theme.Colors.playerBackground
                .ignoresSafeArea()

            if let timeline, !timeline.segments.isEmpty {
                if isCompleted {
                    summaryView(timeline: timeline)
                } else {
                    playerBody(timeline: timeline)
                }
            } else {
                emptyFallbackView
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            let now = Date()
            timer.start(at: now)
            segmentStartedAt = now
            currentSegmentActiveStart = now
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    // MARK: - Active Player

    private func playerBody(timeline: StretchTimeline) -> some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { context in
            let now = context.date
            let segment = timeline.segments[min(currentSegmentIndex, timeline.segments.count - 1)]
            let elapsedInSegment = segmentElapsed(at: now)
            let remaining = max(0, segment.duration - elapsedInSegment)
            let displaySeconds = max(0, Int(ceil(remaining)))
            let progress = segment.duration > 0 ? min(1.0, max(0.0, elapsedInSegment / segment.duration)) : 1.0

            VStack(spacing: Theme.Spacing.lg) {
                topBar(timeline: timeline, currentSegment: segment)

                illustrationCard(segment: segment, timeline: timeline, now: now)

                segmentTitleAndCue(segment: segment, timeline: timeline)

                // Big countdown ring
                ZStack {
                    ProgressRingView(
                        progress: 1.0 - progress,
                        color: segment.isTransition ? Color.white.opacity(0.45) : Theme.Colors.stretch,
                        lineWidth: 12,
                        trackOpacity: 0.18
                    )
                    .frame(width: 156, height: 156)

                    VStack(spacing: 2) {
                        Text("\(displaySeconds)")
                            .font(.system(size: 72, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(.white)

                        if segment.isTransition {
                            Text("Get ready")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(Color.white.opacity(0.75))
                        }
                    }
                }

                nextPreviewLabel(timeline: timeline, currentSegment: segment)

                Spacer(minLength: Theme.Spacing.sm)

                bottomControls(timeline: timeline, now: now)
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.vertical, Theme.Spacing.md)
            .onChange(of: displaySeconds) { _, newVal in
                if newVal == 0 && !timer.isPaused {
                    advanceSegment(timeline: timeline, at: now)
                }
            }
        }
    }

    private func topBar(timeline: StretchTimeline, currentSegment: StretchTimelineSegment) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            Button {
                finishAndClose(completedAll: false)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Theme.Colors.playerSurface))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("End stretch")
            .accessibilityIdentifier("stretch_close_button")

            // 9 step dots (with half-fill for per-side steps)
            HStack(spacing: 6) {
                ForEach(0..<timeline.totalSteps, id: \.self) { stepIdx in
                    stepDot(stepIndex: stepIdx, timeline: timeline, currentSegment: currentSegment)
                }
            }
            .frame(maxWidth: .infinity)

            Text("Set \(timeline.setName)")
                .font(.system(.subheadline, design: .rounded, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, Theme.Spacing.md)
                .frame(minHeight: 36)
                .background(Capsule().fill(Theme.Colors.playerSurface))
        }
    }

    private func stepDot(
        stepIndex: Int,
        timeline: StretchTimeline,
        currentSegment: StretchTimelineSegment
    ) -> some View {
        let currentIdx = currentSegment.stepIndex
        let isCompleted = stepIndex < currentIdx
        let isCurrent = stepIndex == currentIdx && !currentSegment.isTransition
        let isPerSideRight: Bool = {
            if case .work(let idx, _, _, _, let side, _, _) = currentSegment.kind,
               idx == stepIndex, side == .right {
                return true
            }
            return false
        }()
        let isPerSideStep = timeline.segments.contains {
            if case .work(let idx, _, _, _, let side, _, _) = $0.kind, idx == stepIndex, side != nil {
                return true
            }
            return false
        }

        return ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.white.opacity(isCurrent ? 0.35 : 0.18))
                .frame(width: isCurrent ? 22 : 10, height: 8)

            if isCompleted {
                Capsule()
                    .fill(Theme.Colors.stretch)
                    .frame(width: 10, height: 8)
            } else if isCurrent && isPerSideStep {
                Capsule()
                    .fill(Theme.Colors.stretch)
                    .frame(width: isPerSideRight ? 22 : 11, height: 8)
            } else if isCurrent {
                Capsule()
                    .fill(Theme.Colors.stretch)
                    .frame(width: 22, height: 8)
            }
        }
    }

    private func illustrationCard(
        segment: StretchTimelineSegment,
        timeline: StretchTimeline,
        now: Date
    ) -> some View {
        let imagePaths: [String]
        let focusLabels: [String]
        switch segment.kind {
        case .work(_, _, _, let focus, _, _, let imgs):
            imagePaths = imgs
            focusLabels = focus
        case .transition(_, _, _, let nextImgs):
            imagePaths = nextImgs
            focusLabels = []
        }

        let activeImagePath: String? = {
            guard !imagePaths.isEmpty else { return nil }
            let index = Int(now.timeIntervalSince1970 / 2.5) % imagePaths.count
            return imagePaths[index]
        }()

        return ZStack {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.Colors.playerSurface)

            if let path = activeImagePath {
                CachedExerciseImage(
                    relativePath: path,
                    fallbackSymbol: Theme.Symbols.stretch,
                    accentColor: Theme.Colors.stretch,
                    contentMode: .fit
                )
                .padding(Theme.Spacing.md)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            } else {
                VStack(spacing: Theme.Spacing.md) {
                    Image(systemName: Theme.Symbols.stretch)
                        .font(.system(size: 56, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Theme.Colors.stretch)

                    if !focusLabels.isEmpty {
                        Text(focusLabels.map(\.capitalized).joined(separator: " · "))
                            .font(.system(.headline, design: .rounded, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.horizontal, Theme.Spacing.md)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 220)
    }

    @ViewBuilder
    private func segmentTitleAndCue(segment: StretchTimelineSegment, timeline: StretchTimeline) -> some View {
        switch segment.kind {
        case .work(_, _, let name, _, let side, let cue, _):
            VStack(spacing: Theme.Spacing.sm) {
                Text(name)
                    .font(Theme.Typography.title)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                HStack(spacing: Theme.Spacing.sm) {
                    if let side {
                        Text(side.rawValue)
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, Theme.Spacing.md)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Theme.Colors.stretch.opacity(0.28)))
                    }

                    if let cue {
                        Text(cue)
                            .font(.system(.subheadline, design: .rounded, weight: .medium).italic())
                            .foregroundStyle(Theme.Colors.stretch)
                    }
                }
            }

        case .transition(_, let nextName, let nextSide, _):
            VStack(spacing: Theme.Spacing.xs) {
                Text("Get ready · \(Int(segment.duration))")
                    .font(Theme.Typography.title)
                    .roundedDigits()
                    .foregroundStyle(.white)

                Text(nextSide.map { "\(nextName) (\($0.rawValue))" } ?? nextName)
                    .font(Theme.Typography.roundedBody)
                    .foregroundStyle(Color.white.opacity(0.75))
            }
        }
    }

    @ViewBuilder
    private func nextPreviewLabel(timeline: StretchTimeline, currentSegment: StretchTimelineSegment) -> some View {
        let nextWork = timeline.segments.dropFirst(currentSegmentIndex + 1).first {
            if case .work = $0.kind { return true }
            return false
        }
        if case .work(_, _, let nextName, _, let side, _, _) = nextWork?.kind {
            Text(side.map { "Next: \(nextName) (\($0.rawValue))" } ?? "Next: \(nextName)")
                .font(Theme.Typography.caption)
                .foregroundStyle(Color.white.opacity(0.65))
        } else {
            Text("Final step")
                .font(Theme.Typography.caption)
                .foregroundStyle(Color.white.opacity(0.65))
        }
    }

    private func bottomControls(timeline: StretchTimeline, now: Date) -> some View {
        HStack(spacing: Theme.Spacing.xl) {
            Spacer()

            Button {
                togglePause(at: now)
            } label: {
                Image(systemName: timer.isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 72, height: 72)
                    .background(Circle().fill(Theme.Colors.stretch))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(timer.isPaused ? "Resume" : "Pause")

            Button {
                advanceSegment(timeline: timeline, at: now)
            } label: {
                HStack(spacing: 6) {
                    Text("Skip")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    Image(systemName: "forward.end.fill")
                        .font(.subheadline)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, Theme.Spacing.lg)
                .frame(minHeight: 48)
                .background(Capsule().fill(Theme.Colors.playerSurface))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Skip step")

            Spacer()
        }
    }

    // MARK: - Summary

    private func summaryView(timeline: StretchTimeline) -> some View {
        let done = finalActiveSeconds >= targetSeconds
        return VStack(spacing: Theme.Spacing.xl) {
            Spacer()

            Image(systemName: done ? "checkmark.seal.fill" : Theme.Symbols.stretch)
                .font(.system(size: 64, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Theme.Colors.stretch)

            VStack(spacing: Theme.Spacing.sm) {
                Text(done
                    ? "\(formatDuration(finalActiveSeconds)) active · Stretch done ✓"
                    : "\(formatDuration(finalActiveSeconds)) active · Stretch logged"
                )
                .font(Theme.Typography.title)
                .roundedDigits()
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

                Text("Set \(timeline.setName) recorded")
                    .font(Theme.Typography.roundedBody)
                    .foregroundStyle(Color.white.opacity(0.7))
            }

            Spacer()

            Button {
                dismiss()
            } label: {
                Text("Back to Today")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 54)
                    .background(Capsule().fill(Theme.Colors.stretch))
            }
            .buttonStyle(.plain)
        }
        .padding(Theme.Spacing.xl)
    }

    private var emptyFallbackView: some View {
        VStack(spacing: Theme.Spacing.lg) {
            Text("Stretch catalogue unavailable")
                .font(Theme.Typography.cardTitle)
                .foregroundStyle(.white)
            Button("Close") { dismiss() }
                .buttonStyle(.borderedProminent)
        }
    }

    // MARK: - Date-based Timing Helpers

    private func segmentElapsed(at now: Date) -> TimeInterval {
        var total = currentSegmentActiveBeforePause
        if !timer.isPaused, let start = currentSegmentActiveStart {
            total += max(0, now.timeIntervalSince(start))
        }
        return total
    }

    private func togglePause(at now: Date) {
        if timer.isPaused {
            timer.resume(at: now)
            currentSegmentActiveStart = now
        } else {
            if let start = currentSegmentActiveStart {
                currentSegmentActiveBeforePause += max(0, now.timeIntervalSince(start))
                currentSegmentActiveStart = nil
            }
            timer.pause(at: now)
        }
        Haptics.impact(.light)
    }

    private func advanceSegment(timeline: StretchTimeline, at now: Date) {
        let elapsedSeg = segmentElapsed(at: now)
        accumulatedCompletedSegmentActiveSeconds += elapsedSeg

        if currentSegmentIndex + 1 < timeline.segments.count {
            currentSegmentIndex += 1
            currentSegmentActiveBeforePause = 0
            currentSegmentActiveStart = timer.isPaused ? nil : now
            segmentStartedAt = now
            Haptics.impact(.medium)
        } else {
            finishAndClose(completedAll: true)
        }
    }

    private func finishAndClose(completedAll: Bool) {
        let now = Date()
        let totalActive = Int(timer.elapsedActiveSeconds(at: now).rounded(.down))
        finalActiveSeconds = totalActive

        if !loggedOnce && (totalActive > 0 || completedAll) {
            loggedOnce = true
            let start = timer.startedAt ?? now
            onFinish(totalActive, start, now)
        }

        if completedAll {
            Haptics.success()
            isCompleted = true
        } else {
            dismiss()
        }
    }

    private func formatDuration(_ seconds: Int) -> String {
        let mins = seconds / 60
        let secs = seconds % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
