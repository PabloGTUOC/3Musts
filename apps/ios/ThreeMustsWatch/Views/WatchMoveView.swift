import SwiftUI
import ThreeMustsKit

struct WatchMoveView: View {
    @Environment(AppStore.self) private var store

    @State private var selectedBlock: Block = .legs
    @State private var hasInitialized = false
    @State private var crownAmount: Double = 10
    @FocusState private var isCrownFocused: Bool

    private var roundedCrownAmount: Int {
        max(1, min(100, Int(crownAmount.rounded())))
    }

    var body: some View {
        let exercise = store.exercise(for: selectedBlock)
        let blockColor = Theme.Colors.color(for: selectedBlock)

        ScrollView {
            VStack(spacing: 5) {
                // 3 block rings in a row
                HStack(spacing: 6) {
                    ForEach(Block.allCases, id: \.self) { block in
                        blockRingButton(block: block)
                    }
                }

                // Selected exercise name + L+R badge
                HStack(spacing: 4) {
                    Text(exercise?.localizedName(language: store.language) ?? selectedBlock.displayName(language: store.language))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .multilineTextAlignment(.center)

                    if exercise?.isUnilateral == true {
                        Text("L+R")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(blockColor))
                    }
                }
                .accessibilityIdentifier("watch_move_exercise_name")

                // Big +5, +10, +20, +25 buttons (2x2 grid)
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                    spacing: 5
                ) {
                    ForEach([5, 10, 20, 25], id: \.self) { amount in
                        Button {
                            addReps(amount)
                        } label: {
                            Text("+\(amount)")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 33)
                                .background(
                                    Capsule().fill(blockColor.opacity(0.32))
                                )
                                .overlay(
                                    Capsule().strokeBorder(blockColor.opacity(0.65), lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("watch_add_\(amount)")
                    }
                }

                // Digital Crown custom amount (1...100) + Add + Undo
                HStack(spacing: 6) {
                    Button {
                        isCrownFocused = true
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "digitalcrown.arrow.clockwise")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(blockColor)
                            Text("+\(roundedCrownAmount)")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 36)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.10))
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(isCrownFocused ? blockColor : Color.clear, lineWidth: 1.5)
                        )
                    }
                    .buttonStyle(.plain)
                    .focusable(true)
                    .focused($isCrownFocused)
                    .digitalCrownRotation(
                        $crownAmount,
                        from: 1,
                        through: 100,
                        by: 1,
                        sensitivity: .medium,
                        isContinuous: false,
                        isHapticFeedbackEnabled: true
                    )
                    .accessibilityIdentifier("watch_crown_picker")

                    Button {
                        addReps(roundedCrownAmount)
                    } label: {
                        Text("Add")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(Capsule().fill(blockColor))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("watch_crown_add")

                    Button {
                        if store.undoLastRep(block: selectedBlock) {
                            WatchHaptics.click()
                        }
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(store.canUndo(block: selectedBlock) ? .white : .secondary)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Color.white.opacity(0.10)))
                    }
                    .buttonStyle(.plain)
                    .disabled(!store.canUndo(block: selectedBlock))
                    .accessibilityLabel(Text("Undo"))
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
        }
        .background(Color.black)
        .onAppear {
            if !hasInitialized {
                hasInitialized = true
                let target = store.evaluation.move.targetReps
                selectedBlock = Block.allCases.first { store.evaluation.move.reps(for: $0) < target } ?? .legs
            }
            isCrownFocused = true
        }
    }

    private func blockRingButton(block: Block) -> some View {
        let selected = selectedBlock == block
        let tint = Theme.Colors.color(for: block)
        let reps = store.evaluation.move.reps(for: block)
        let target = max(1, store.evaluation.move.targetReps)
        let progress = Double(reps) / Double(target)

        return Button {
            selectedBlock = block
            WatchHaptics.click()
        } label: {
            VStack(spacing: 2) {
                ZStack {
                    WatchProgressRing(progress: progress, color: tint, lineWidth: 4.5)
                        .frame(width: 36, height: 36)
                    Text("\(reps)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(reps >= target ? tint : .white)
                }

                Text(block.displayName(language: store.language))
                    .font(.system(size: 10, weight: selected ? .bold : .medium, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(selected ? tint : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? tint.opacity(0.14) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? tint : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("watch_block_\(block.rawValue)")
    }

    private func addReps(_ amount: Int) {
        let beforeReps = store.evaluation.move.reps(for: selectedBlock)
        let target = store.evaluation.move.targetReps
        store.logReps(block: selectedBlock, reps: amount)

        if beforeReps < target && (beforeReps + amount) >= target {
            WatchHaptics.success()
        } else {
            WatchHaptics.click()
        }
    }
}
