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

    @State private var showTips = false
    @State private var detailExercise: CatalogueExercise?
    @State private var wasPausedBeforeInfo = false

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
        .sheet(item: $detailExercise, onDismiss: {
            if !wasPausedBeforeInfo && timer.isPaused {
                togglePause(at: Date())
            }
        }) { exercise in
            ExerciseDetailSheet(
                exercise: exercise,
                block: nil,
                accentColor: Theme.Colors.stretch,
                targetReps: 100
            )
            .environment(store)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            let now = Date()
            timer.start(at: now)
            segmentStartedAt = now
            currentSegmentActiveStart = now
            SoftBellPlayer.shared.playGo() // the first posture starts right away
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

            VStack(spacing: Theme.Spacing.md) {
                topBar(timeline: timeline, currentSegment: segment, now: now)

                illustrationCard(segment: segment, now: now)

                segmentTitleAndCue(segment: segment, displaySeconds: displaySeconds)

                // Big countdown ring
                ZStack {
                    ProgressRingView(
                        progress: 1.0 - progress,
                        color: segment.isTransition ? Color.white.opacity(0.45) : Theme.Colors.stretch,
                        lineWidth: 10,
                        trackOpacity: 0.18
                    )
                    .frame(width: 124, height: 124)

                    VStack(spacing: 2) {
                        Text("\(displaySeconds)")
                            .font(.system(size: 56, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(.white)

                        if segment.isTransition {
                            Text("Get ready")
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                                .padding(.horizontal, 14)
                                .foregroundStyle(Color.white.opacity(0.75))
                        }
                    }
                }

                howToPanel(segment: segment)

                nextPreviewLabel(timeline: timeline, currentSegment: segment)

                bottomControls(timeline: timeline, now: now)
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.vertical, Theme.Spacing.sm)
            .onChange(of: displaySeconds) { _, newVal in
                if segment.isTransition && (1...3).contains(newVal) && !timer.isPaused {
                    SoftBellPlayer.shared.playTick()
                }
                if newVal == 0 && !timer.isPaused {
                    advanceSegment(timeline: timeline, at: now)
                }
            }
        }
    }

    private func topBar(
        timeline: StretchTimeline,
        currentSegment: StretchTimelineSegment,
        now: Date
    ) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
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
            .accessibilityLabel(Text("End stretch"))
            .accessibilityIdentifier("stretch_close_button")

            // 9 step dots (with half-fill for per-side steps)
            HStack(spacing: 5) {
                ForEach(0..<timeline.totalSteps, id: \.self) { stepIdx in
                    stepDot(stepIndex: stepIdx, timeline: timeline, currentSegment: currentSegment)
                }
            }
            .frame(maxWidth: .infinity)

            Text("Set \(timeline.setName)")
                .font(.system(.caption, design: .rounded, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, Theme.Spacing.sm)
                .frame(minHeight: 34)
                .background(Capsule().fill(Theme.Colors.playerSurface))

            Button {
                openInfo(for: currentSegment, at: now)
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Theme.Colors.playerSurface))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Exercise details"))
            .accessibilityIdentifier("stretch_info_button")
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
            if case .work(let idx, _, _, _, let side, _, _, _, _, _) = currentSegment.kind,
               idx == stepIndex, side == .right {
                return true
            }
            return false
        }()
        let isPerSideStep = timeline.segments.contains {
            if case .work(let idx, _, _, _, let side, _, _, _, _, _) = $0.kind, idx == stepIndex, side != nil {
                return true
            }
            return false
        }

        return ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.white.opacity(isCurrent ? 0.35 : 0.18))
                .frame(width: isCurrent ? 20 : 9, height: 7)

            if isCompleted {
                Capsule()
                    .fill(Theme.Colors.stretch)
                    .frame(width: 9, height: 7)
            } else if isCurrent && isPerSideStep {
                Capsule()
                    .fill(Theme.Colors.stretch)
                    .frame(width: isPerSideRight ? 20 : 10, height: 7)
            } else if isCurrent {
                Capsule()
                    .fill(Theme.Colors.stretch)
                    .frame(width: 20, height: 7)
            }
        }
    }

    private func illustrationCard(
        segment: StretchTimelineSegment,
        now: Date
    ) -> some View {
        let imagePaths: [String]
        let focusLabels: [String]
        let customSymbol: String?

        switch segment.kind {
        case .work(_, _, _, let focus, _, _, let imgs, _, _, let symbol):
            imagePaths = imgs
            focusLabels = focus
            customSymbol = symbol
        case .transition(_, _, _, let nextFocus, _, let nextImgs, _, let nextSymbol):
            imagePaths = nextImgs
            focusLabels = nextFocus
            customSymbol = nextSymbol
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
                    fallbackSymbol: customSymbol ?? Theme.Symbols.stretch,
                    accentColor: Theme.Colors.stretch,
                    contentMode: .fit
                )
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(Theme.Spacing.sm)
            } else {
                VStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: customSymbol ?? Theme.Symbols.stretch)
                        .font(.system(size: 56, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Theme.Colors.stretch)

                    if !focusLabels.isEmpty {
                        Text(
                            focusLabels
                                .map { StretchFocusFormatter.displayName(for: $0, language: store.language) }
                                .joined(separator: " · ")
                        )
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.horizontal, Theme.Spacing.md)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 164)
    }

    @ViewBuilder
    private func segmentTitleAndCue(segment: StretchTimelineSegment, displaySeconds: Int) -> some View {
        switch segment.kind {
        case .work(_, _, let name, _, let side, let cue, _, _, _, _):
            VStack(spacing: 6) {
                Text(name)
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                HStack(spacing: Theme.Spacing.sm) {
                    if let side {
                        Text(side.label(language: store.language))
                            .font(.system(.caption, design: .rounded, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, Theme.Spacing.md)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Theme.Colors.stretch.opacity(0.28)))
                    }

                    if let cue {
                        Text(cue)
                            .font(.system(.subheadline, design: .rounded, weight: .semibold).italic())
                            .foregroundStyle(Theme.Colors.stretch)
                            .padding(.horizontal, Theme.Spacing.sm)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Theme.Colors.stretch.opacity(0.14)))
                    }
                }
            }

        case .transition(_, _, let nextName, _, let nextSide, _, _, _):
            VStack(spacing: 4) {
                Text("Get ready · \(displaySeconds)")
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .roundedDigits()
                    .foregroundStyle(.white)

                Group {
                    if let nextSide {
                        Text("Next: \(nextName) (\(nextSide.label(language: store.language)))")
                    } else {
                        Text("Next: \(nextName)")
                    }
                }
                .font(Theme.Typography.roundedBody)
                .foregroundStyle(Color.white.opacity(0.82))
                .multilineTextAlignment(.center)
            }
        }
    }

    // MARK: - How-to Panel

    @ViewBuilder
    private func howToPanel(segment: StretchTimelineSegment) -> some View {
        switch segment.kind {
        case .work(_, _, _, _, _, _, _, let instructions, let tips, _):
            let lines = Array(instructions.prefix(5))
            if !lines.isEmpty || !tips.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    HStack {
                        Text("How to")
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(.white)

                        Spacer()

                        if !tips.isEmpty {
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    showTips.toggle()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "lightbulb.fill")
                                        .font(.caption2)
                                        .foregroundStyle(Theme.Colors.streak)
                                    Text("Tips")
                                        .font(.system(.caption, design: .rounded, weight: .semibold))
                                    Image(systemName: showTips ? "chevron.up" : "chevron.down")
                                        .font(.caption2.weight(.bold))
                                }
                                .foregroundStyle(.white.opacity(0.85))
                                .padding(.horizontal, Theme.Spacing.sm)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(Color.white.opacity(0.08)))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("stretch_tips_toggle")
                        }
                    }

                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { idx, line in
                                HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                                    Text("\(idx + 1).")
                                        .font(.system(.footnote, design: .rounded, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(Theme.Colors.stretch)
                                        .frame(width: 18, alignment: .leading)

                                    Text(line)
                                        .font(.system(.footnote, design: .default))
                                        .foregroundStyle(.white.opacity(0.88))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }

                            if showTips && !tips.isEmpty {
                                Divider()
                                    .background(Color.white.opacity(0.12))
                                    .padding(.vertical, 2)

                                ForEach(Array(tips.enumerated()), id: \.offset) { _, tip in
                                    HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                                        Image(systemName: "lightbulb.fill")
                                            .font(.caption2)
                                            .foregroundStyle(Theme.Colors.streak)
                                            .padding(.top, 3)

                                        Text(tip)
                                            .font(.system(.caption, design: .default))
                                            .foregroundStyle(.white.opacity(0.76))
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 120)
                }
                .padding(Theme.Spacing.md)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous)
                        .fill(Theme.Colors.playerSurface)
                )
                .accessibilityIdentifier("stretch_howto_panel")
            }

        case .transition(_, _, _, _, _, _, let nextInstructions, _):
            let previewLines = Array(nextInstructions.prefix(2))
            if !previewLines.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Get into position")
                        .font(.system(.caption, design: .rounded, weight: .bold))
                        .foregroundStyle(Theme.Colors.stretch)

                    ForEach(Array(previewLines.enumerated()), id: \.offset) { idx, line in
                        HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                            Text("\(idx + 1).")
                                .font(.system(.footnote, design: .rounded, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(Color.white.opacity(0.6))
                                .frame(width: 18, alignment: .leading)

                            Text(line)
                                .font(.system(.footnote, design: .default))
                                .foregroundStyle(.white.opacity(0.88))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.Spacing.md)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous)
                        .fill(Theme.Colors.playerSurface)
                )
                .accessibilityIdentifier("stretch_transition_preview")
            }
        }
    }

    @ViewBuilder
    private func nextPreviewLabel(timeline: StretchTimeline, currentSegment: StretchTimelineSegment) -> some View {
        if currentSegment.isTransition {
            EmptyView()
        } else {
            let nextWork = timeline.segments.dropFirst(currentSegmentIndex + 1).first {
                if case .work = $0.kind { return true }
                return false
            }
            if case .work(_, _, let nextName, _, let side, _, _, _, _, _) = nextWork?.kind {
                Group {
                    if let side {
                        Text("Next: \(nextName) (\(side.label(language: store.language)))")
                    } else {
                        Text("Next: \(nextName)")
                    }
                }
                .font(Theme.Typography.caption)
                .foregroundStyle(Color.white.opacity(0.65))
            } else {
                Text("Final step")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Color.white.opacity(0.65))
            }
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
                    .frame(width: 68, height: 68)
                    .background(Circle().fill(Theme.Colors.stretch))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(timer.isPaused ? Text("Resume") : Text("Pause"))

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
            .accessibilityLabel(Text("Skip step"))
            .accessibilityIdentifier("stretch_skip_button")

            Spacer()
        }
    }

    // MARK: - Summary

    private func summaryView(timeline: StretchTimeline) -> some View {
        let done = finalActiveSeconds >= targetSeconds
        let wasLogged = finalActiveSeconds >= 30
        return VStack(spacing: Theme.Spacing.xl) {
            Spacer()

            Image(systemName: done ? "checkmark.seal.fill" : Theme.Symbols.stretch)
                .font(.system(size: 64, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Theme.Colors.stretch)

            VStack(spacing: Theme.Spacing.sm) {
                Group {
                    if done {
                        Text("\(formatDuration(finalActiveSeconds)) active · Stretch done ✓")
                    } else if wasLogged {
                        Text("\(formatDuration(finalActiveSeconds)) active · Stretch logged")
                    } else {
                        Text("\(formatDuration(finalActiveSeconds)) active · Under 30 s (not logged)")
                    }
                }
                .font(Theme.Typography.title)
                .roundedDigits()
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

                Group {
                    if wasLogged {
                        Text("Set \(timeline.setName) recorded")
                    } else {
                        Text("Sessions under 30 seconds are skipped")
                    }
                }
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

    // MARK: - Info Sheet & Timing Helpers

    private func openInfo(for segment: StretchTimelineSegment, at now: Date) {
        guard let ex = store.catalogueExercise(id: segment.exerciseId) else { return }
        wasPausedBeforeInfo = timer.isPaused
        if !timer.isPaused {
            togglePause(at: now)
        }
        detailExercise = ex
    }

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
            showTips = false
            Haptics.impact(.medium)
            // Sound cues: a chime when a posture ends, a rising "go" when the next one starts.
            if timeline.segments[currentSegmentIndex].isTransition {
                SoftBellPlayer.shared.playChime()
            } else {
                SoftBellPlayer.shared.playGo()
            }
        } else {
            SoftBellPlayer.shared.playChime()
            finishAndClose(completedAll: true)
        }
    }

    private func finishAndClose(completedAll: Bool) {
        let now = Date()
        let totalActive = Int(timer.elapsedActiveSeconds(at: now).rounded(.down))
        finalActiveSeconds = totalActive

        // Ignore noisy exits under 30 active seconds
        if !loggedOnce && totalActive >= 30 {
            loggedOnce = true
            let start = timer.startedAt ?? now
            onFinish(totalActive, start, now)
        }

        if completedAll {
            if totalActive >= 30 {
                Haptics.success()
            }
            isCompleted = true
        } else {
            dismiss()
        }
    }

    private func formatDuration(_ seconds: Int) -> String {
        DayRules.formattedClockDuration(seconds, locale: L10n.locale(for: store.language))
    }
}
