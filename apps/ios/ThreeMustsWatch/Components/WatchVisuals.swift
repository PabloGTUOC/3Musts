import SwiftUI
import ThreeMustsKit
import WatchKit

// MARK: - Watch Rings Component

struct WatchProgressRing: View {
    var progress: Double
    var color: Color
    var lineWidth: CGFloat = 6
    var trackOpacity: Double = 0.22

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(trackOpacity), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1.0, max(0.0, progress)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.snappy(duration: 0.35), value: progress)
        }
    }
}

struct WatchTripleRings: View {
    let stretchProgress: Double
    let meditateProgress: Double
    let moveProgress: Double
    let mustsDone: Int

    var body: some View {
        ZStack {
            WatchProgressRing(progress: stretchProgress, color: Theme.Colors.stretch, lineWidth: 8)
                .frame(width: 96, height: 96)

            WatchProgressRing(progress: meditateProgress, color: Theme.Colors.meditate, lineWidth: 8)
                .frame(width: 74, height: 74)

            WatchProgressRing(progress: moveProgress, color: Theme.Colors.move, lineWidth: 8)
                .frame(width: 52, height: 52)

            Text("\(mustsDone) of 3")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
    }
}

// MARK: - Watch Haptics & Sound

@MainActor
enum WatchHaptics {
    static func click() {
        WKInterfaceDevice.current().play(.click)
    }

    static func stepChange() {
        WKInterfaceDevice.current().play(.directionUp)
    }

    static func start() {
        WKInterfaceDevice.current().play(.start)
    }

    static func success() {
        WKInterfaceDevice.current().play(.success)
    }
}
