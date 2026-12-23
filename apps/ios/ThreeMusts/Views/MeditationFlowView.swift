import SwiftUI
import ThreeMustsKit
import UIKit

struct MeditationFlowView: View {
    let targetSeconds: Int
    let breathHolds: Bool
    let catalogue: CatalogueMeditations?
    @Binding var selectedPractice: MeditationPracticeKind
    let onFinish: (MeditationPracticeKind, Int, Date, Date) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedOpener: MeditationOpenerKind = .box
    @State private var phase: FlowPhase = .setup
    @State private var timer = ActiveIntervalTimer()
    @State private var timeline: MeditationTimeline?
    @State private var lastSegmentId: Int?
    @State private var loggedOnce = false
    @State private var finalElapsedSeconds = 0
    @State private var showEndEarlyConfirm = false

    private enum FlowPhase {
        case setup
        case active
        case completed
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Theme.Colors.meditationNightTop, Theme.Colors.meditationNightBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            switch phase {
            case .setup:
                setupView
            case .active:
                if let timeline {
                    sessionView(timeline: timeline)
                }
            case .completed:
                summaryView
            }
        }
        .preferredColorScheme(.dark)
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    // MARK: - Setup Sheet

    private var setupView: some View {
        let minutes = max(1, targetSeconds / 60)

        return ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(Color.white.opacity(0.10)))
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Text("\(minutes) min")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.Colors.meditate)
                        .padding(.horizontal, Theme.Spacing.md)
                        .frame(minHeight: 36)
                        .background(Capsule().fill(Theme.Colors.meditate.opacity(0.20)))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Meditate")
                        .font(Theme.Typography.screenTitle)
                        .foregroundStyle(.white)
                    Text("Choose a practice and opening breath.")
                        .font(Theme.Typography.roundedBody)
                        .foregroundStyle(Color.white.opacity(0.7))
                }

                // 3 practice cards
                VStack(spacing: Theme.Spacing.md) {
                    ForEach(MeditationPracticeKind.allCases) { practice in
                        let selected = selectedPractice == practice
                        Button {
                            selectedPractice = practice
                            Haptics.impact(.light)
                        } label: {
                            HStack(spacing: Theme.Spacing.lg) {
                                Image(systemName: practice.symbolName)
                                    .font(.system(size: 24, weight: .semibold))
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(selected ? .white : Theme.Colors.meditate)
                                    .frame(width: 40)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(practice.displayName)
                                        .font(Theme.Typography.cardTitle)
                                        .foregroundStyle(.white)
                                    Text(practice.subtitle)
                                        .font(Theme.Typography.caption)
                                        .foregroundStyle(Color.white.opacity(0.72))
                                        .fixedSize(horizontal: false, vertical: true)
                                }

                                Spacer()

                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(selected ? Theme.Colors.meditate : Color.white.opacity(0.3))
                            }
                            .padding(Theme.Spacing.lg)
                            .background(
                                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                                    .fill(selected ? Theme.Colors.meditate.opacity(0.22) : Color.white.opacity(0.06))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                                    .strokeBorder(selected ? Theme.Colors.meditate : Color.white.opacity(0.08), lineWidth: selected ? 2 : 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Opener segmented control
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    Text("Opening breath")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Color.white.opacity(0.7))

                    Picker("Opening breath", selection: $selectedOpener) {
                        ForEach(MeditationOpenerKind.allCases) { opener in
                            Text(opener.label(breathHolds: breathHolds)).tag(opener)
                        }
                    }
                    .pickerStyle(.segmented)

                    if !breathHolds {
                        Text("Breath holds are turned off in your settings.")
                            .font(.caption)
                            .foregroundStyle(Color.white.opacity(0.58))
                    }
                }

                Button {
                    beginSession()
                } label: {
                    Text("Begin")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 54)
                        .background(Capsule().fill(Theme.Colors.meditate))
                }
                .buttonStyle(.plain)
                .padding(.top, Theme.Spacing.sm)
                .accessibilityIdentifier("meditate_begin_button")
            }
            .padding(Theme.Spacing.lg)
        }
    }

    // MARK: - Active Session

    private func sessionView(timeline: MeditationTimeline) -> some View {
        TimelineView(.periodic(from: .now, by: 0.08)) { context in
            let now = context.date
            let elapsed = timer.elapsedActiveSeconds(at: now)
            let totalDuration = max(1.0, TimeInterval(timeline.totalTargetSeconds))
            let overallProgress = min(1.0, max(0.0, elapsed / totalDuration))
            let remainingTotal = max(0, Int(ceil(totalDuration - elapsed)))
            let currentSeg = timeline.segment(at: elapsed)
            let breathing = currentSeg.map {
                MeditationTimeline.breathingState(for: $0, elapsedInSession: elapsed)
            } ?? (phase: BreathingPhaseKind.inhale, remainingSeconds: 4, targetScale: 0.75)

            VStack(spacing: Theme.Spacing.xl) {
                // Thin overall progress bar at the very top
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.12))
                            .frame(height: 4)
                        Capsule()
                            .fill(Theme.Colors.meditate)
                            .frame(width: geo.size.width * overallProgress, height: 4)
                    }
                }
                .frame(height: 4)

                // Segment label + remaining time
                VStack(spacing: 6) {
                    Text(currentSeg?.topLabel ?? "Meditate")
                        .font(Theme.Typography.cardTitle)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)

                    Text(formatDuration(remainingTotal))
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.65))
                }

                Spacer()

                // Central breathing circle
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Theme.Colors.meditate.opacity(0.45),
                                    Theme.Colors.meditate.opacity(0.10),
                                    .clear
                                ],
                                center: .center,
                                startRadius: 30,
                                endRadius: 150
                            )
                        )
                        .frame(width: 280, height: 280)
                        .scaleEffect(breathing.targetScale)

                    Circle()
                        .fill(Theme.Colors.meditate.opacity(0.75))
                        .frame(width: 176, height: 176)
                        .scaleEffect(breathing.targetScale)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.white.opacity(0.28), lineWidth: 1.5)
                                .scaleEffect(breathing.targetScale)
                        )
                }
                .animation(.easeInOut(duration: 0.25), value: breathing.targetScale)

                VStack(spacing: Theme.Spacing.sm) {
                    Text("\(breathing.phase.label) · \(breathing.remainingSeconds)")
                        .font(.system(.title2, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)

                    if let seg = currentSeg, case .opener = seg.kind {
                        Text(timeline.dizzinessWarning)
                            .font(.caption)
                            .foregroundStyle(Color.white.opacity(0.62))
                            .multilineTextAlignment(.center)
                    } else if let seg = currentSeg {
                        Text(guidanceLine(for: seg, catalogue: catalogue))
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Color.white.opacity(0.72))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, Theme.Spacing.lg)
                    }
                }

                Spacer()

                // Minimal controls: pause & end
                HStack(spacing: Theme.Spacing.lg) {
                    Button {
                        if timer.isPaused {
                            timer.resume(at: now)
                        } else {
                            timer.pause(at: now)
                        }
                        Haptics.impact(.light)
                    } label: {
                        Label(
                            timer.isPaused ? "Resume" : "Pause",
                            systemImage: timer.isPaused ? "play.fill" : "pause.fill"
                        )
                        .font(.system(.body, design: .rounded, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, Theme.Spacing.xl)
                        .frame(minHeight: 52)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                    }
                    .buttonStyle(.plain)

                    Button {
                        if remainingTotal > 0 {
                            showEndEarlyConfirm = true
                        } else {
                            completeSession(at: now)
                        }
                    } label: {
                        Text("End")
                            .font(.system(.body, design: .rounded, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.85))
                            .padding(.horizontal, Theme.Spacing.xl)
                            .frame(minHeight: 52)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(Theme.Spacing.lg)
            .onChange(of: currentSeg?.id) { _, newSegId in
                if let newSegId, newSegId != lastSegmentId {
                    lastSegmentId = newSegId
                    SoftBellPlayer.shared.playChime()
                    Haptics.impact(.soft)
                }
            }
            .onChange(of: remainingTotal) { _, rem in
                if rem == 0 && !timer.isPaused && phase == .active {
                    completeSession(at: now)
                }
            }
            .alert("End session early?", isPresented: $showEndEarlyConfirm) {
                Button("Keep going", role: .cancel) {}
                Button("End and save", role: .destructive) {
                    completeSession(at: Date())
                }
            } message: {
                Text("This session hasn't reached today's target yet.")
            }
        }
    }

    private var summaryView: some View {
        let done = finalElapsedSeconds >= targetSeconds

        return VStack(spacing: Theme.Spacing.xl) {
            Spacer()

            Image(systemName: done ? "checkmark.seal.fill" : Theme.Symbols.meditate)
                .font(.system(size: 64, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Theme.Colors.meditate)

            VStack(spacing: Theme.Spacing.sm) {
                Text(done
                    ? "\(formatDuration(finalElapsedSeconds)) · Meditate done ✓"
                    : "\(formatDuration(finalElapsedSeconds)) · Meditate logged"
                )
                .font(Theme.Typography.title)
                .roundedDigits()
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

                Text(selectedPractice.displayName)
                    .font(Theme.Typography.roundedBody)
                    .foregroundStyle(Color.white.opacity(0.72))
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
                    .background(Capsule().fill(Theme.Colors.meditate))
            }
            .buttonStyle(.plain)
        }
        .padding(Theme.Spacing.xl)
    }

    // MARK: - Actions & Helpers

    private func beginSession() {
        let built = MeditationTimeline(
            targetSeconds: targetSeconds,
            practice: selectedPractice,
            opener: selectedOpener,
            breathHolds: breathHolds,
            catalogue: catalogue
        )
        timeline = built
        lastSegmentId = built.segments.first?.id
        timer = ActiveIntervalTimer()
        let now = Date()
        timer.start(at: now)
        UIApplication.shared.isIdleTimerDisabled = true
        SoftBellPlayer.shared.playChime()
        Haptics.impact(.medium)
        phase = .active
    }

    private func completeSession(at now: Date) {
        let elapsed = Int(timer.elapsedActiveSeconds(at: now).rounded(.down))
        finalElapsedSeconds = elapsed
        UIApplication.shared.isIdleTimerDisabled = false

        if !loggedOnce && elapsed > 0 {
            loggedOnce = true
            let start = timer.startedAt ?? now
            onFinish(selectedPractice, elapsed, start, now)
        }
        SoftBellPlayer.shared.playChime()
        Haptics.success()
        phase = .completed
    }

    private func guidanceLine(for segment: MeditationTimelineSegment, catalogue: CatalogueMeditations?) -> String {
        switch segment.kind {
        case .settle:
            return catalogue?.segments?.settle?.guidance
                ?? "Let your shoulders drop and notice the weight of your body."
        case .close:
            return catalogue?.segments?.close?.guidance
                ?? "Rest in ordinary awareness and open your eyes when ready."
        case .opener:
            return ""
        case .main(let practice, let area):
            switch practice {
            case .breathObservation:
                return "Choose the nostrils or the belly. When the mind wanders, label it \"thinking\" and return."
            case .bodyScan:
                if let area {
                    return "Notice sensations in your \(area) without trying to fix or change them."
                }
                return "Move attention slowly from feet to face."
            case .breathCounting:
                return "Count each out-breath from 1 to 10, then restart at 1."
            }
        }
    }

    private func formatDuration(_ seconds: Int) -> String {
        let mins = seconds / 60
        let secs = seconds % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
