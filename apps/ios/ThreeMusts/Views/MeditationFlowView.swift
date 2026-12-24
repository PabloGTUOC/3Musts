import SwiftUI
import ThreeMustsKit
import UIKit

struct MeditationFlowView: View {
    let targetSeconds: Int
    let breathHolds: Bool
    var language: String = "en"
    let catalogue: CatalogueMeditations?
    @Binding var selectedPractice: MeditationPracticeKind
    let onFinish: (MeditationPracticeKind, Int, Date, Date) -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage("meditation_voice_guidance_enabled") private var voiceGuidanceEnabled: Bool = true

    @State private var selectedOpener: MeditationOpenerKind = .box
    @State private var phase: FlowPhase = .setup
    @State private var timer = ActiveIntervalTimer()
    @State private var timeline: MeditationTimeline?
    @State private var guidanceCues: [GuidanceSchedule.Cue] = []
    @State private var nextCueIndex = 0
    @State private var displayedCueText: String = ""
    @State private var displayedCueExpiresAt: TimeInterval = 0
    @State private var isCueVisible = false
    @State private var lastSegmentId: Int?
    @State private var loggedOnce = false
    @State private var finalElapsedSeconds = 0
    @State private var showEndEarlyConfirm = false

    @State private var speechPlayer = MeditationSpeechPlayer()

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
            speechPlayer.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    // MARK: - Setup Sheet

    private var setupView: some View {
        let minutes = max(1, targetSeconds / 60)
        let hasEnhanced = MeditationSpeechPlayer.hasEnhancedVoice(for: language)

        return ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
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
                    .accessibilityIdentifier("meditate_setup_close_button")

                    Spacer()

                    Text(DayRules.formattedMinutes(minutes, locale: L10n.locale(for: language)))
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.Colors.meditate)
                        .padding(.horizontal, Theme.Spacing.md)
                        .frame(minHeight: 36)
                        .background(Capsule().fill(Theme.Colors.meditate.opacity(0.20)))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Meditate")
                        .font(Theme.Typography.title)
                        .foregroundStyle(.white)
                    Text("Choose a practice, voice guidance, and opening breath.")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Color.white.opacity(0.7))
                }

                // 5 practice cards
                VStack(spacing: 10) {
                    ForEach(MeditationPracticeKind.allCases) { practice in
                        let selected = selectedPractice == practice
                        let catPractice = catalogue?.practices?.first { $0.id == practice.rawValue }
                        let title = catPractice?.localizedName(language: language) ?? practice.displayName(language: language)
                        let line = catPractice?.localizedDescription(language: language) ?? practice.subtitle(language: language)
                        let symbol = catPractice?.icon ?? practice.symbolName

                        Button {
                            selectedPractice = practice
                            Haptics.impact(.light)
                        } label: {
                            HStack(spacing: Theme.Spacing.md) {
                                Image(systemName: symbol)
                                    .font(.system(size: 20, weight: .semibold))
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(selected ? .white : Theme.Colors.meditate)
                                    .frame(width: 32)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(title)
                                        .font(.system(.headline, design: .rounded, weight: .semibold))
                                        .foregroundStyle(.white)
                                    Text(line)
                                        .font(.caption)
                                        .foregroundStyle(Color.white.opacity(0.72))
                                        .fixedSize(horizontal: false, vertical: true)
                                }

                                Spacer()

                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(selected ? Theme.Colors.meditate : Color.white.opacity(0.3))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .background(
                                RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous)
                                    .fill(selected ? Theme.Colors.meditate.opacity(0.22) : Color.white.opacity(0.06))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous)
                                    .strokeBorder(selected ? Theme.Colors.meditate : Color.white.opacity(0.08), lineWidth: selected ? 2 : 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("practice_card_\(practice.rawValue)")
                    }
                }

                // Voice guidance toggle
                VStack(alignment: .leading, spacing: 6) {
                    Toggle(isOn: $voiceGuidanceEnabled) {
                        HStack(spacing: Theme.Spacing.md) {
                            Image(systemName: voiceGuidanceEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(Theme.Colors.meditate)
                                .frame(width: 26)

                            VStack(alignment: .leading, spacing: 1) {
                                Text("Voice guidance")
                                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                                    .foregroundStyle(.white)
                                Text(LocalizedStringKey(voiceGuidanceEnabled ? "Spoken cues and on-screen text" : "Silent with on-screen text"))
                                    .font(.caption2)
                                    .foregroundStyle(Color.white.opacity(0.65))
                            }
                        }
                    }
                    .tint(Theme.Colors.meditate)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous)
                            .fill(Color.white.opacity(0.06))
                    )
                    .accessibilityIdentifier("voice_guidance_toggle")

                    if voiceGuidanceEnabled && !hasEnhanced {
                        Text("For a more natural voice: Settings → Accessibility → Spoken Content → Voices.")
                            .font(.caption2)
                            .foregroundStyle(Color.white.opacity(0.58))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                // Opener segmented control
                VStack(alignment: .leading, spacing: 6) {
                    Text("Opening breath")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Color.white.opacity(0.7))

                    Picker("Opening breath", selection: $selectedOpener) {
                        ForEach(MeditationOpenerKind.allCases) { opener in
                            Text(opener.label(breathHolds: breathHolds, language: language)).tag(opener)
                        }
                    }
                    .pickerStyle(.segmented)

                    if !breathHolds {
                        Text("Breath holds are turned off in your settings.")
                            .font(.caption2)
                            .foregroundStyle(Color.white.opacity(0.58))
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.top, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.lg)
        }
        .safeAreaInset(edge: .bottom) {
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
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.top, Theme.Spacing.sm)
            .padding(.bottom, Theme.Spacing.md)
            .background(
                LinearGradient(
                    colors: [Theme.Colors.meditationNightBottom.opacity(0.0), Theme.Colors.meditationNightBottom.opacity(0.95)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .accessibilityIdentifier("meditate_begin_button")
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
                    Text(currentSeg?.topLabel(language: language, catalogue: catalogue) ?? L10n.string("Meditate", language: language))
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

                // Phase label & fading guidance text under the breathing circle
                VStack(spacing: Theme.Spacing.md) {
                    phaseHeadline(for: currentSeg, breathing: breathing)

                    ZStack {
                        Text(displayedCueText)
                            .font(.system(.body, design: .rounded, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.92))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, Theme.Spacing.lg)
                            .opacity(isCueVisible ? 1.0 : 0.0)
                            .animation(.easeInOut(duration: 0.55), value: isCueVisible)
                            .accessibilityIdentifier("meditation_cue_text")
                    }
                    .frame(minHeight: 68)

                    if let seg = currentSeg, case .opener = seg.kind {
                        Text(timeline.dizzinessWarning)
                            .font(.caption)
                            .foregroundStyle(Color.white.opacity(0.58))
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
                            speechPlayer.resume()
                        } else {
                            timer.pause(at: now)
                            speechPlayer.pause()
                        }
                        Haptics.impact(.light)
                    } label: {
                        Label(
                            timer.isPaused ? LocalizedStringKey("Resume") : LocalizedStringKey("Pause"),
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
                    .accessibilityIdentifier("meditate_end_button")
                }
            }
            .padding(Theme.Spacing.lg)
            .onChange(of: elapsed) { _, newElapsed in
                guard !timer.isPaused, phase == .active else { return }
                advanceGuidanceCues(at: newElapsed)
            }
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

    @ViewBuilder
    private func phaseHeadline(
        for segment: MeditationTimelineSegment?,
        breathing: (phase: BreathingPhaseKind, remainingSeconds: Int, targetScale: CGFloat)
    ) -> some View {
        switch segment?.kind {
        case .settle:
            Text("Breathe naturally")
                .font(.system(.title2, design: .rounded, weight: .semibold))
                .foregroundStyle(.white)
                .accessibilityIdentifier("meditation_settle_label")

        case .opener:
            Text("\(breathing.phase.label(language: language)) · \(breathing.remainingSeconds)")
                .font(.system(.title2, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)

        case .main(_, let areaName):
            if let areaName {
                Text(MeditationTimelineSegment.localizedBodyScanArea(areaName, language: language, catalogue: catalogue))
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            } else {
                Text("Breathe naturally")
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
            }

        case .close, .none:
            Text("Rest in awareness")
                .font(.system(.title3, design: .rounded, weight: .semibold))
                .foregroundStyle(.white.opacity(0.80))
        }
    }

    private var summaryView: some View {
        let done = finalElapsedSeconds >= targetSeconds
        let practiceName = catalogue?.practices?
            .first { $0.id == selectedPractice.rawValue }?
            .localizedName(language: language)
            ?? selectedPractice.displayName(language: language)

        return VStack(spacing: Theme.Spacing.xl) {
            Spacer()

            Image(systemName: done ? "checkmark.seal.fill" : Theme.Symbols.meditate)
                .font(.system(size: 64, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Theme.Colors.meditate)

            VStack(spacing: Theme.Spacing.sm) {
                Group {
                    if done {
                        Text("\(formatDuration(finalElapsedSeconds)) · Meditate done ✓")
                    } else {
                        Text("\(formatDuration(finalElapsedSeconds)) · Meditate logged")
                    }
                }
                .font(Theme.Typography.title)
                .roundedDigits()
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

                Text(practiceName)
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
            .accessibilityIdentifier("meditate_summary_done_button")
        }
        .padding(Theme.Spacing.xl)
    }

    // MARK: - Actions & Cue Scheduling

    private func beginSession() {
        let built = MeditationTimeline(
            targetSeconds: targetSeconds,
            practice: selectedPractice,
            opener: selectedOpener,
            breathHolds: breathHolds,
            catalogue: catalogue,
            language: language
        )
        let schedule = GuidanceSchedule.build(
            practice: selectedPractice,
            totalSeconds: targetSeconds,
            opener: selectedOpener,
            breathHolds: breathHolds,
            language: language,
            catalogue: catalogue
        )

        timeline = built
        guidanceCues = schedule
        nextCueIndex = 0
        displayedCueText = ""
        displayedCueExpiresAt = 0
        isCueVisible = false
        lastSegmentId = built.segments.first?.id

        timer = ActiveIntervalTimer()
        let now = Date()
        timer.start(at: now)
        UIApplication.shared.isIdleTimerDisabled = true
        if voiceGuidanceEnabled {
            speechPlayer.prepareAudioSession()
        }
        SoftBellPlayer.shared.playChime()
        Haptics.impact(.medium)
        phase = .active
        advanceGuidanceCues(at: 0)
    }

    private func advanceGuidanceCues(at elapsed: TimeInterval) {
        while nextCueIndex < guidanceCues.count && elapsed >= guidanceCues[nextCueIndex].at {
            let cue = guidanceCues[nextCueIndex]
            nextCueIndex += 1

            displayedCueText = cue.text
            let minHold: TimeInterval = cue.kind == .opener ? 2.2 : 6.0
            let padding: TimeInterval = cue.kind == .opener ? 1.0 : 3.5
            displayedCueExpiresAt = cue.at + max(minHold, cue.estimatedDuration + padding)

            withAnimation(.easeInOut(duration: 0.55)) {
                isCueVisible = true
            }

            if voiceGuidanceEnabled {
                speechPlayer.speak(cue.text, language: language)
            }
        }

        if isCueVisible && elapsed >= displayedCueExpiresAt {
            withAnimation(.easeInOut(duration: 0.55)) {
                isCueVisible = false
            }
        }
    }

    private func completeSession(at now: Date) {
        speechPlayer.stop()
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

    private func formatDuration(_ seconds: Int) -> String {
        DayRules.formattedClockDuration(seconds, locale: L10n.locale(for: language))
    }
}
