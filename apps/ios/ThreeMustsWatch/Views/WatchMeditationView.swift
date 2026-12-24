import AVFoundation
import SwiftUI
import ThreeMustsKit
import WatchKit

@MainActor
@Observable
final class WatchMeditationController: NSObject, WKExtendedRuntimeSessionDelegate {
    enum Phase {
        case picker
        case active
        case completed
    }

    private(set) var phase: Phase = .picker
    private(set) var timer = ActiveIntervalTimer()
    private(set) var timeline: MeditationTimeline?
    private(set) var guidanceCues: [GuidanceSchedule.Cue] = []
    private(set) var displayedCueText: String = ""
    private(set) var finalElapsedSeconds = 0

    private var nextCueIndex = 0
    private var displayedCueExpiresAt: TimeInterval = 0
    private var lastSegmentId: Int?
    private var extendedSession: WKExtendedRuntimeSession?
    private var loggedOnce = false
    private var voiceEnabled = false
    private var language = "en"
    private var synthesizer = AVSpeechSynthesizer()
    private var onComplete: ((MeditationPracticeKind, Int, Date, Date) -> Void)?
    private var selectedPractice: MeditationPracticeKind = .breathCounting

    func start(
        practice: MeditationPracticeKind,
        opener: MeditationOpenerKind,
        targetSeconds: Int,
        breathHolds: Bool,
        voiceEnabled: Bool,
        language: String,
        catalogue: CatalogueMeditations?,
        onComplete: @escaping (MeditationPracticeKind, Int, Date, Date) -> Void
    ) {
        self.selectedPractice = practice
        self.voiceEnabled = voiceEnabled
        self.language = language
        self.onComplete = onComplete
        self.loggedOnce = false

        let built = MeditationTimeline(
            targetSeconds: targetSeconds,
            practice: practice,
            opener: opener,
            breathHolds: breathHolds,
            catalogue: catalogue,
            language: language
        )
        let schedule = GuidanceSchedule.build(
            practice: practice,
            totalSeconds: targetSeconds,
            opener: opener,
            breathHolds: breathHolds,
            language: language,
            catalogue: catalogue
        )

        self.timeline = built
        self.guidanceCues = schedule
        self.nextCueIndex = 0
        self.displayedCueText = ""
        self.displayedCueExpiresAt = 0
        self.lastSegmentId = built.segments.first?.id

        let now = Date()
        self.timer = ActiveIntervalTimer()
        self.timer.start(at: now)
        self.phase = .active

        startExtendedRuntimeSession()
        WatchHaptics.start()
        advanceCues(at: 0)
    }

    func togglePause(at now: Date = Date()) {
        if timer.isPaused {
            timer.resume(at: now)
            if synthesizer.isPaused { synthesizer.continueSpeaking() }
        } else {
            timer.pause(at: now)
            if synthesizer.isSpeaking { synthesizer.pauseSpeaking(at: .word) }
        }
        WatchHaptics.click()
    }

    func tick(elapsed: TimeInterval, segmentId: Int?, now: Date) {
        guard phase == .active, !timer.isPaused else { return }
        if let segmentId, segmentId != lastSegmentId {
            lastSegmentId = segmentId
            WatchHaptics.stepChange()
        }
        advanceCues(at: elapsed)
        if let timeline, elapsed >= TimeInterval(timeline.totalTargetSeconds) {
            complete(at: now)
        }
    }

    func complete(at now: Date = Date()) {
        guard phase == .active else { return }
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        let elapsed = Int(timer.elapsedActiveSeconds(at: now).rounded(.down))
        finalElapsedSeconds = elapsed

        if !loggedOnce && elapsed > 0 {
            loggedOnce = true
            let start = timer.startedAt ?? now
            onComplete?(selectedPractice, elapsed, start, now)
        }
        endExtendedRuntimeSession()
        WatchHaptics.success()
        phase = .completed
    }

    func resetToPicker() {
        phase = .picker
    }

    private func advanceCues(at elapsed: TimeInterval) {
        while nextCueIndex < guidanceCues.count && elapsed >= guidanceCues[nextCueIndex].at {
            let cue = guidanceCues[nextCueIndex]
            nextCueIndex += 1
            displayedCueText = cue.text
            let minHold: TimeInterval = cue.kind == .opener ? 2.2 : 6.0
            let padding: TimeInterval = cue.kind == .opener ? 1.0 : 3.5
            displayedCueExpiresAt = cue.at + max(minHold, cue.estimatedDuration + padding)

            if voiceEnabled {
                speak(cue.text)
            }
        }
        if !displayedCueText.isEmpty && elapsed >= displayedCueExpiresAt {
            displayedCueText = ""
        }
    }

    private func speak(_ text: String) {
        let prefix = language.lowercased().hasPrefix("es") ? "es" : (language.lowercased().hasPrefix("de") ? "de" : "en")
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = VoicePicker.best(for: prefix)
        utterance.rate = VoicePicker.calmRate
        synthesizer.speak(utterance)
    }

    // MARK: - WKExtendedRuntimeSession (mindfulness)

    private func startExtendedRuntimeSession() {
        let session = WKExtendedRuntimeSession()
        session.delegate = self
        self.extendedSession = session
        session.start()
    }

    private func endExtendedRuntimeSession() {
        extendedSession?.invalidate()
        extendedSession = nil
    }

    nonisolated func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}

    nonisolated func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        Task { @MainActor in
            if self.phase == .active {
                self.complete(at: Date())
            }
        }
    }

    nonisolated func extendedRuntimeSession(
        _ extendedRuntimeSession: WKExtendedRuntimeSession,
        didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason,
        error: Error?
    ) {}
}

// MARK: - Watch Meditation View

struct WatchMeditationView: View {
    @Environment(AppStore.self) private var store
    @AppStorage("meditation_voice_guidance_enabled") private var voiceEnabled: Bool = false
    @State private var selectedPractice: MeditationPracticeKind = .breathCounting
    @State private var selectedOpener: MeditationOpenerKind = .box
    @State private var controller = WatchMeditationController()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            switch controller.phase {
            case .picker:
                pickerView
            case .active:
                if let timeline = controller.timeline {
                    activeSessionView(timeline: timeline)
                }
            case .completed:
                summaryView
            }
        }
    }

    private var pickerView: some View {
        let minutes = max(1, store.evaluation.meditate.targetSeconds / 60)

        return ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Meditate")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Text(DayRules.formattedMinutes(minutes, locale: L10n.locale(for: store.language)))
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Theme.Colors.meditate)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Theme.Colors.meditate.opacity(0.22)))
                }

                ForEach(MeditationPracticeKind.allCases) { practice in
                    let selected = selectedPractice == practice
                    let practiceName = store.catalogue?.meditations.practices?
                        .first { $0.id == practice.rawValue }?
                        .localizedName(language: store.language)
                        ?? practice.displayName(language: store.language)
                    Button {
                        selectedPractice = practice
                        WatchHaptics.click()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: practice.symbolName)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(selected ? .white : Theme.Colors.meditate)
                                .frame(width: 18)
                            Text(practiceName)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Spacer()
                            if selected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(Theme.Colors.meditate)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(selected ? Theme.Colors.meditate.opacity(0.28) : Color.white.opacity(0.08))
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("watch_practice_\(practice.rawValue)")
                }

                // Voice toggle (default OFF on Watch)
                Toggle(isOn: $voiceEnabled) {
                    Label("Voice", systemImage: voiceEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                }
                .tint(Theme.Colors.meditate)

                Button {
                    controller.start(
                        practice: selectedPractice,
                        opener: selectedOpener,
                        targetSeconds: store.evaluation.meditate.targetSeconds,
                        breathHolds: store.breathHolds,
                        voiceEnabled: voiceEnabled,
                        language: store.language,
                        catalogue: store.catalogue?.meditations
                    ) { practice, seconds, startedAt, endedAt in
                        store.logMeditationSession(
                            practice: practice,
                            seconds: seconds,
                            startedAt: startedAt,
                            endedAt: endedAt
                        )
                    }
                } label: {
                    Text("Begin")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Capsule().fill(Theme.Colors.meditate))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("watch_meditate_begin")
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
    }

    private func activeSessionView(timeline: MeditationTimeline) -> some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { context in
            let now = context.date
            let elapsed = controller.timer.elapsedActiveSeconds(at: now)
            let total = max(1.0, TimeInterval(timeline.totalTargetSeconds))
            let remSeconds = max(0, Int(ceil(total - elapsed)))
            let seg = timeline.segment(at: elapsed)
            let breathing = seg.map {
                MeditationTimeline.breathingState(for: $0, elapsedInSession: elapsed)
            } ?? (phase: BreathingPhaseKind.inhale, remainingSeconds: 4, targetScale: 0.75)

            VStack(spacing: 6) {
                HStack {
                    Text(seg?.topLabel(language: store.language, catalogue: store.catalogue?.meditations) ?? L10n.string("Meditate", language: store.language))
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.Colors.meditate)
                        .lineLimit(1)
                    Spacer()
                    Text(formatDuration(remSeconds))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                // Scaled breathing circle
                ZStack {
                    Circle()
                        .fill(Theme.Colors.meditate.opacity(0.28))
                        .frame(width: 78, height: 78)
                        .scaleEffect(breathing.targetScale)

                    Circle()
                        .fill(Theme.Colors.meditate.opacity(0.75))
                        .frame(width: 56, height: 56)
                        .scaleEffect(breathing.targetScale)
                }
                .animation(.easeInOut(duration: 0.25), value: breathing.targetScale)
                .frame(height: 82)

                if case .opener = seg?.kind {
                    Text("\(breathing.phase.label(language: store.language)) · \(breathing.remainingSeconds)")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }

                let fallbackName = store.catalogue?.meditations.practices?
                    .first { $0.id == selectedPractice.rawValue }?
                    .localizedName(language: store.language)
                    ?? selectedPractice.displayName(language: store.language)
                Text(controller.displayedCueText.isEmpty ? fallbackName : controller.displayedCueText)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.88))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .frame(minHeight: 34)

                HStack(spacing: 8) {
                    Button {
                        controller.togglePause(at: now)
                    } label: {
                        Image(systemName: controller.timer.isPaused ? "play.fill" : "pause.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 32)
                            .background(Capsule().fill(Theme.Colors.meditate.opacity(0.35)))
                    }
                    .buttonStyle(.plain)

                    Button {
                        controller.complete(at: now)
                    } label: {
                        Text("End")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(width: 54, height: 32)
                            .background(Capsule().fill(Color.white.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .onChange(of: elapsed) { _, newVal in
                controller.tick(elapsed: newVal, segmentId: seg?.id, now: now)
            }
        }
    }

    private var summaryView: some View {
        let secs = controller.finalElapsedSeconds
        let done = secs >= store.evaluation.meditate.targetSeconds

        return VStack(spacing: 10) {
            Image(systemName: done ? "checkmark.seal.fill" : Theme.Symbols.meditate)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Theme.Colors.meditate)

            Group {
                if done {
                    Text("\(formatDuration(secs)) · Meditate done ✓")
                } else {
                    Text("\(formatDuration(secs)) logged")
                }
            }
            .font(.system(.headline, design: .rounded, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)

            Button {
                controller.resetToPicker()
            } label: {
                Text("Done")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(Capsule().fill(Theme.Colors.meditate))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
    }

    private func formatDuration(_ seconds: Int) -> String {
        DayRules.formattedClockDuration(seconds, locale: L10n.locale(for: store.language))
    }
}
