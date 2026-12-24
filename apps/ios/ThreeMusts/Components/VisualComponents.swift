import AVFoundation
import SwiftUI
import ThreeMustsKit
import UIKit

// MARK: - 3Musts Overlapping Circles Logo

struct ThreeCirclesMark: View {
    var size: CGFloat = 56
    var isPulsing: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        let circleSize = size * 0.56
        let offset = size * 0.20

        ZStack {
            Circle()
                .fill(Theme.Colors.stretch.opacity(0.88))
                .frame(width: circleSize, height: circleSize)
                .offset(y: -offset)

            Circle()
                .fill(Theme.Colors.meditate.opacity(0.88))
                .frame(width: circleSize, height: circleSize)
                .offset(x: -offset * 0.92, y: offset * 0.68)

            Circle()
                .fill(Theme.Colors.move.opacity(0.88))
                .frame(width: circleSize, height: circleSize)
                .offset(x: offset * 0.92, y: offset * 0.68)
        }
        .frame(width: size, height: size)
        .scaleEffect(isPulsing && !reduceMotion ? (pulse ? 1.08 : 0.94) : 1.0)
        .opacity(isPulsing && !reduceMotion ? (pulse ? 1.0 : 0.82) : 1.0)
        .onAppear {
            guard isPulsing, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .onChange(of: isPulsing) { _, active in
            guard active, !reduceMotion else {
                pulse = false
                return
            }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}

// MARK: - Single Progress Ring

struct ProgressRingView: View {
    var progress: Double
    var color: Color
    var lineWidth: CGFloat = 8
    var trackOpacity: Double = 0.16
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(trackOpacity), lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: min(1.0, max(0.0, progress)))
                .stroke(
                    color,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(Theme.Motion.ringAnimation(reduceMotion: reduceMotion), value: progress)
        }
    }
}

// MARK: - Day Hero Triple Concentric Rings

struct TripleConcentricRingsView: View {
    var stretchProgress: Double
    var meditateProgress: Double
    var moveProgress: Double
    var mustsDone: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            // Subtle glow when all 3 are complete
            if mustsDone == 3 {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Theme.Colors.move.opacity(0.22),
                                Theme.Colors.meditate.opacity(0.10),
                                .clear
                            ],
                            center: .center,
                            startRadius: 20,
                            endRadius: 96
                        )
                    )
                    .frame(width: 184, height: 184)
            }

            // Outer: Stretch
            ProgressRingView(
                progress: stretchProgress,
                color: Theme.Colors.stretch,
                lineWidth: 11
            )
            .frame(width: 132, height: 132)

            // Middle: Meditate
            ProgressRingView(
                progress: meditateProgress,
                color: Theme.Colors.meditate,
                lineWidth: 11
            )
            .frame(width: 102, height: 102)

            // Inner: Move
            ProgressRingView(
                progress: moveProgress,
                color: Theme.Colors.move,
                lineWidth: 11
            )
            .frame(width: 72, height: 72)

            VStack(spacing: 0) {
                Text("\(mustsDone) of 3")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(Theme.Colors.primaryText)
            }
            .animation(Theme.Motion.ringAnimation(reduceMotion: reduceMotion), value: mustsDone)
        }
        .frame(width: 142, height: 142)
    }
}

// MARK: - Cached Exercise Image

struct CachedExerciseImage: View {
    let relativePath: String?
    var fallbackSymbol: String = "figure.strengthtraining.functional"
    var accentColor: Color = Theme.Colors.move
    var contentMode: ContentMode = .fill

    @Environment(AppStore.self) private var store
    @State private var uiImage: UIImage?

    var body: some View {
        Group {
            if let uiImage {
                Image(uiImage: uiImage)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                ZStack {
                    accentColor.opacity(0.12)
                    Image(systemName: fallbackSymbol)
                        .font(.system(size: 24, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(accentColor)
                }
            }
        }
        .task(id: relativePath) {
            await loadImage()
        }
    }

    private func loadImage() async {
        guard let relativePath else {
            uiImage = nil
            return
        }
        if let data = store.cachedImageData(for: relativePath), let img = UIImage(data: data) {
            uiImage = img
            return
        }
        let cache = MediaCache()
        if let data = await cache.cachedImageData(for: relativePath), let img = UIImage(data: data) {
            uiImage = img
        } else {
            uiImage = nil
        }
    }
}

// MARK: - Soft Meditation Chime & Haptics

@MainActor
final class SoftBellPlayer {
    static let shared = SoftBellPlayer()
    private var players: [AVAudioPlayer] = []
    private let chimeData: Data
    private let goData: Data
    private let tickData: Data

    private init() {
        // Meditation bell / end-of-hold chime: warm 528 Hz with a soft overtone.
        self.chimeData = Self.wav(duration: 1.4) { t in
            let wave = 0.72 * sin(2 * .pi * 528 * t) + 0.28 * sin(2 * .pi * 1056 * t) * exp(-2 * t)
            return wave * min(1, t / 0.015) * exp(-3.2 * t) * 0.45
        }
        // Hold start: two quick rising notes (G5 → C6), bright but short.
        self.goData = Self.wav(duration: 0.55) { t in
            let f = t < 0.14 ? 784.0 : 1046.5
            let local = t < 0.14 ? t : t - 0.14
            let env = min(1, local / 0.008) * exp(-(t < 0.14 ? 9.0 : 6.0) * local)
            return sin(2 * .pi * f * t) * env * 0.42
        }
        // Countdown tick before a hold starts.
        self.tickData = Self.wav(duration: 0.12) { t in
            sin(2 * .pi * 1320 * t) * min(1, t / 0.004) * exp(-38 * t) * 0.32
        }
    }

    /// Meditation segment bell; also played when a stretch hold ends.
    func playChime() { play(chimeData, volume: 0.35) }
    /// A stretch hold begins.
    func playGo() { play(goData, volume: 0.5) }
    /// "3, 2, 1" during the stretch "Get ready" transition.
    func playTick() { play(tickData, volume: 0.35) }

    private func play(_ data: Data, volume: Float) {
        do {
            let session = AVAudioSession.sharedInstance()
            if session.category != .playback {
                // Audible with the ring switch on silent (a workout timer), mixed over music.
                try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            }
            try session.setActive(true)
            let p = try AVAudioPlayer(data: data)
            p.volume = volume
            p.prepareToPlay()
            p.play()
            players.removeAll { !$0.isPlaying }
            players.append(p)
        } catch {
            // Silently ignore in environments without audio output
        }
    }

    private static func wav(duration: Double, _ sample: (Double) -> Double) -> Data {
        let sampleRate = 22050
        let count = Int(Double(sampleRate) * duration)
        var samples = [Int16](repeating: 0, count: count)
        for i in 0..<count {
            let value = sample(Double(i) / Double(sampleRate))
            samples[i] = Int16(max(-1.0, min(1.0, value)) * Double(Int16.max))
        }

        var data = Data()
        let byteRate = UInt32(sampleRate * 2)
        let dataSize = UInt32(count * 2)
        let chunkSize = UInt32(36) + dataSize

        func appendUInt32(_ v: UInt32) {
            var le = v.littleEndian
            data.append(Data(bytes: &le, count: 4))
        }
        func appendUInt16(_ v: UInt16) {
            var le = v.littleEndian
            data.append(Data(bytes: &le, count: 2))
        }

        data.append(contentsOf: "RIFF".utf8)
        appendUInt32(chunkSize)
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8)
        appendUInt32(16)
        appendUInt16(1) // PCM
        appendUInt16(1) // mono
        appendUInt32(UInt32(sampleRate))
        appendUInt32(byteRate)
        appendUInt16(2) // block align
        appendUInt16(16) // bits per sample
        data.append(contentsOf: "data".utf8)
        appendUInt32(dataSize)
        samples.withUnsafeBufferPointer { buf in
            data.append(UnsafeBufferPointer(start: UnsafeRawPointer(buf.baseAddress)?.assumingMemoryBound(to: UInt8.self), count: Int(dataSize)))
        }
        return data
    }
}

@MainActor
enum Haptics {
    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .medium) {
        let gen = UIImpactFeedbackGenerator(style: style)
        gen.prepare()
        gen.impactOccurred()
    }

    static func success() {
        let gen = UINotificationFeedbackGenerator()
        gen.prepare()
        gen.notificationOccurred(.success)
    }
}

// MARK: - Guided Meditation Speech Player

@MainActor
final class MeditationSpeechPlayer {
    private let synthesizer = AVSpeechSynthesizer()

    static func languagePrefix(for language: String) -> String {
        let lower = language.lowercased()
        if lower.hasPrefix("es") { return "es" }
        if lower.hasPrefix("de") { return "de" }
        return "en"
    }

    static func bestVoice(for language: String) -> AVSpeechSynthesisVoice? {
        VoicePicker.best(for: languagePrefix(for: language))
    }

    static func hasEnhancedVoice(for language: String) -> Bool {
        let prefix = languagePrefix(for: language)
        return AVSpeechSynthesisVoice.speechVoices().contains {
            $0.language.lowercased().hasPrefix(prefix) &&
            ($0.quality == .enhanced || $0.quality == .premium)
        }
    }

    func prepareAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers, .mixWithOthers])
            try session.setActive(true)
        } catch {
            // Silently ignore in environments without audio hardware
        }
    }

    func speak(_ text: String, language: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        prepareAudioSession()
        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = Self.bestVoice(for: language)
        utterance.rate = VoicePicker.calmRate
        utterance.pitchMultiplier = 1.0 // pitch shifting makes synthetic voices sound eerie
        utterance.preUtteranceDelay = 0.0
        utterance.postUtteranceDelay = 0.1
        synthesizer.speak(utterance)
    }

    func pause() {
        if synthesizer.isSpeaking && !synthesizer.isPaused {
            synthesizer.pauseSpeaking(at: .word)
        }
    }

    func resume() {
        if synthesizer.isPaused {
            synthesizer.continueSpeaking()
        }
    }

    func stop() {
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }
}

// MARK: - Shared Sync Status Badge

struct SyncStatusBadge: View {
    let isOffline: Bool
    let pendingSyncCount: Int
    let isSyncingNow: Bool

    var body: some View {
        Group {
            if isOffline && pendingSyncCount > 0 {
                HStack(spacing: 4) {
                    Circle().fill(Theme.Colors.streak).frame(width: 6, height: 6)
                    Text("Offline · \(pendingSyncCount) to sync")
                        .font(.caption2.weight(.medium))
                        .roundedDigits()
                        .foregroundStyle(Theme.Colors.secondaryText)
                }
            } else if isOffline {
                HStack(spacing: 4) {
                    Circle().fill(Theme.Colors.secondaryText).frame(width: 6, height: 6)
                    Text("Offline")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Theme.Colors.secondaryText)
                }
            } else if pendingSyncCount > 0 {
                HStack(spacing: 4) {
                    Circle().fill(Theme.Colors.meditate).frame(width: 6, height: 6)
                    Text("\(pendingSyncCount) to sync")
                        .font(.caption2.weight(.medium))
                        .roundedDigits()
                        .foregroundStyle(Theme.Colors.secondaryText)
                }
            } else if isSyncingNow {
                HStack(spacing: 4) {
                    Circle().fill(Theme.Colors.move).frame(width: 6, height: 6)
                    Text("Syncing")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Theme.Colors.secondaryText)
                }
            } else {
                HStack(spacing: 4) {
                    Circle().fill(Theme.Colors.move).frame(width: 6, height: 6)
                    Text("Synced")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Theme.Colors.secondaryText)
                }
            }
        }
        .accessibilityIdentifier("sync_status_label")
    }
}

// MARK: - Debug Server Override Card

#if DEBUG
struct DebugServerCard: View {
    @Environment(AppStore.self) private var store
    @State private var serverInput: String = ""
    @State private var serverSavedHint: LocalizedStringKey?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                Text("Server (Debug)")
                    .font(Theme.Typography.cardTitle)
                    .foregroundStyle(Theme.Colors.primaryText)
                Spacer()
                Text("LAN test")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Theme.Colors.streakText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Theme.Colors.streak.opacity(0.18)))
            }

            TextField("http://192.168.1.10:8088", text: $serverInput)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .autocorrectionDisabled()
                .font(.system(.subheadline, design: .monospaced))
                .padding(.horizontal, Theme.Spacing.md)
                .frame(minHeight: 46)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                        .fill(Theme.Colors.surfaceSubtle)
                )
                .accessibilityIdentifier("debug_server_field")

            HStack(spacing: Theme.Spacing.sm) {
                Button {
                    let trimmed = serverInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard let url = URL(string: trimmed), url.scheme != nil, url.host != nil else {
                        serverSavedHint = "Enter a valid http(s) URL."
                        return
                    }
                    UserDefaults.standard.set(trimmed, forKey: ServerConfig.debugOverrideKey)
                    NotificationManager.shared.updateBaseURL(url)
                    serverSavedHint = "Using \(trimmed)"
                    Task {
                        await store.updateBaseURL(url)
                    }
                } label: {
                    Text("Save & Sync")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(Theme.Colors.move))
                }
                .buttonStyle(.plain)

                Button {
                    UserDefaults.standard.removeObject(forKey: ServerConfig.debugOverrideKey)
                    let def = ServerConfig.defaultBaseURL
                    serverInput = def.absoluteString
                    NotificationManager.shared.updateBaseURL(def)
                    serverSavedHint = "Reset to default"
                    Task {
                        await store.updateBaseURL(def)
                    }
                } label: {
                    Text("Reset")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(Theme.Colors.secondaryText)
                        .padding(.horizontal, Theme.Spacing.lg)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(Theme.Colors.surfaceSubtle))
                }
                .buttonStyle(.plain)
            }

            if let serverSavedHint {
                Text(serverSavedHint)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.secondaryText)
            }
        }
        .threeMustsCard()
        .onAppear {
            if serverInput.isEmpty {
                serverInput = store.serverBaseURLString
            }
        }
    }
}
#endif
