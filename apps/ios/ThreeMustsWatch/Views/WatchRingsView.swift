import SwiftUI
import ThreeMustsKit

struct WatchRingsView: View {
    @Environment(AppStore.self) private var store

    private var stretchProgress: Double {
        store.evaluation.stretch.done
            ? 1.0
            : Double(store.evaluation.stretch.bestSeconds) / Double(max(1, store.evaluation.stretch.targetSeconds))
    }

    private var meditateProgress: Double {
        store.evaluation.meditate.done
            ? 1.0
            : Double(store.evaluation.meditate.bestSeconds) / Double(max(1, store.evaluation.meditate.targetSeconds))
    }

    private var moveProgress: Double {
        let target = Double(max(1, store.evaluation.move.targetReps))
        return store.evaluation.move.done ? 1.0 : (
            min(1.0, Double(store.evaluation.move.legs) / target)
                + min(1.0, Double(store.evaluation.move.core) / target)
                + min(1.0, Double(store.evaluation.move.upper) / target)
        ) / 3.0
    }

    private var repsLeft: Int {
        let target = max(1, store.evaluation.move.targetReps)
        return max(0, target - store.evaluation.move.legs)
            + max(0, target - store.evaluation.move.core)
            + max(0, target - store.evaluation.move.upper)
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                HStack(spacing: 4) {
                    Image(systemName: Theme.Symbols.streak)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.Colors.streak)
                    Text("\(store.streakCurrent)d")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Theme.Colors.streak)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Theme.Colors.streak.opacity(0.18)))

                Spacer()

                if store.pendingSyncCount > 0 {
                    Circle()
                        .fill(store.isOffline ? Theme.Colors.streak : Theme.Colors.meditate)
                        .frame(width: 7, height: 7)
                }
            }

            WatchTripleRings(
                stretchProgress: stretchProgress,
                meditateProgress: meditateProgress,
                moveProgress: moveProgress,
                mustsDone: store.evaluation.mustsDone
            )

            VStack(spacing: 2) {
                Group {
                    if store.evaluation.complete {
                        Text("All three done ✓")
                    } else {
                        Text("\(repsLeft) reps left")
                    }
                }
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(store.evaluation.complete ? Theme.Colors.move : .white)

                HStack(spacing: 12) {
                    miniMustSymbol(
                        Theme.Symbols.stretch,
                        must: .stretch,
                        done: store.evaluation.stretch.done,
                        color: Theme.Colors.stretch
                    )
                    miniMustSymbol(
                        Theme.Symbols.meditate,
                        must: .meditate,
                        done: store.evaluation.meditate.done,
                        color: Theme.Colors.meditate
                    )
                    miniMustSymbol(
                        Theme.Symbols.move,
                        must: .move,
                        done: store.evaluation.move.done,
                        color: Theme.Colors.move
                    )
                }
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }

    private func miniMustSymbol(_ symbol: String, must: Must, done: Bool, color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(color)
            if done {
                Image(systemName: "checkmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(color)
            }
        }
        .opacity(done ? 1.0 : 0.9)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            done
                ? Text("\(must.displayName(language: store.language)), done")
                : Text("\(must.displayName(language: store.language)), remaining")
        )
    }
}
