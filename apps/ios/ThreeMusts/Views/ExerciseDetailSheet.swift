import SwiftUI
import ThreeMustsKit

struct ExerciseDetailSheet: View {
    let initialExercise: CatalogueExercise
    let block: Block?
    let accentColor: Color
    let targetReps: Int
    var planDate: String? = nil
    var allowSwap: Bool = false

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var currentExercise: CatalogueExercise
    @State private var isAnimatingMovement = false
    @State private var showSwapSheet = false

    init(
        exercise: CatalogueExercise,
        block: Block?,
        accentColor: Color,
        targetReps: Int,
        planDate: String? = nil,
        allowSwap: Bool = false
    ) {
        self.initialExercise = exercise
        self.block = block
        self.accentColor = accentColor
        self.targetReps = targetReps
        self.planDate = planDate
        self.allowSwap = allowSwap
        _currentExercise = State(initialValue: exercise)
    }

    private var exercise: CatalogueExercise {
        currentExercise
    }

    private var accentTextColor: Color {
        if let block {
            return Theme.Colors.textColor(for: block)
        }
        return accentColor
    }

    private var effectivePlanDate: String {
        planDate ?? store.todayDate
    }

    private var canSwapOnDate: Bool {
        allowSwap && block != nil && effectivePlanDate >= store.todayDate
    }

    var body: some View {
        let name = exercise.localizedName(language: store.language)
        let description = exercise.localizedDescription(language: store.language)
        let steps = exercise.localizedInstructions(language: store.language)
        let tips = exercise.localizedTips(language: store.language)
        let primaryMuscles = exercise.muscles?.primary ?? []
        let secondaryMuscles = exercise.muscles?.secondary ?? []

        ZStack {
            Theme.Colors.background
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    headerRow(name: name)

                    mediaSection

                    chipsRow

                    if let description {
                        Text(description)
                            .font(Theme.Typography.body)
                            .foregroundStyle(Theme.Colors.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let block {
                        let earlier = store.earlierRepsBreakdown(
                            localDate: effectivePlanDate,
                            block: block,
                            excludingExerciseId: exercise.id
                        )
                        if !earlier.isEmpty {
                            earlierRepsBanner(earlier)
                        }
                    }

                    if exercise.isUnilateral {
                        unilateralCallout
                    }

                    if !steps.isEmpty {
                        howToCard(steps: steps)
                    }

                    if !tips.isEmpty {
                        tipsCard(tips: tips)
                    }

                    if !primaryMuscles.isEmpty || !secondaryMuscles.isEmpty {
                        musclesSection(primary: primaryMuscles, secondary: secondaryMuscles)
                    }

                    if let block, canSwapOnDate {
                        swapExerciseButton(block: block)
                    }
                }
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.top, Theme.Spacing.lg)
                .padding(.bottom, Theme.Spacing.xxl)
            }
        }
        .sheet(isPresented: $showSwapSheet) {
            if let block {
                SwapExerciseSheet(
                    date: effectivePlanDate,
                    block: block,
                    currentExercise: exercise,
                    accentColor: accentColor
                ) { swappedExercise in
                    currentExercise = swappedExercise
                }
                .environment(store)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
    }

    // MARK: - Header

    private func headerRow(name: String) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            Text(name)
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.Colors.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("exercise_detail_title")

            Spacer(minLength: Theme.Spacing.sm)

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.Colors.primaryText)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Theme.Colors.surface))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Close exercise details"))
            .accessibilityIdentifier("exercise_detail_close_button")
        }
    }

    // MARK: - Start <-> Peak Media Section

    @ViewBuilder
    private var mediaSection: some View {
        if let start = exercise.startImage, let peak = exercise.peakImage {
            VStack(spacing: Theme.Spacing.sm) {
                if isAnimatingMovement {
                    CrossfadeMovementView(startPath: start.path, peakPath: peak.path, accentColor: accentColor)
                } else {
                    HStack(spacing: Theme.Spacing.md) {
                        poseCard(label: "Start", path: start.path)
                        poseCard(label: "Peak", path: peak.path)
                    }
                }

                HStack(spacing: 6) {
                    Image(systemName: isAnimatingMovement ? "square.grid.2x2" : "play.circle.fill")
                        .font(.caption.weight(.semibold))
                    Text(
                        isAnimatingMovement
                            ? LocalizedStringKey("Tap to show Start & Peak side by side")
                            : LocalizedStringKey("Tap images to animate movement")
                    )
                        .font(Theme.Typography.caption)
                }
                .foregroundStyle(accentTextColor)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.25)) {
                    isAnimatingMovement.toggle()
                }
                Haptics.impact(.light)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(
                isAnimatingMovement
                    ? Text("Animating movement. Double tap for side by side")
                    : Text("Start and peak images. Double tap to animate")
            )
        } else if let single = exercise.images.first {
            CachedExerciseImage(
                relativePath: single.path,
                fallbackSymbol: exercise.customSymbolName ?? Theme.Symbols.move,
                accentColor: accentColor,
                contentMode: .fit
            )
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .frame(maxWidth: .infinity)
            .frame(height: 190)
            .padding(Theme.Spacing.md)
            .threeMustsCard(padding: 0)
        } else {
            VStack(spacing: Theme.Spacing.md) {
                Image(systemName: exercise.customSymbolName ?? Theme.Symbols.stretch)
                    .font(.system(size: 56, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(accentColor)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 150)
            .threeMustsCard()
        }
    }

    private func poseCard(label: LocalizedStringKey, path: String) -> some View {
        VStack(spacing: Theme.Spacing.sm) {
            CachedExerciseImage(
                relativePath: path,
                fallbackSymbol: Theme.Symbols.move,
                accentColor: accentColor,
                contentMode: .fit
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .frame(maxWidth: .infinity)
            .frame(height: 132)
            .padding(.horizontal, Theme.Spacing.sm)
            .padding(.top, Theme.Spacing.sm)

            Text(label)
                .font(.system(.caption, design: .rounded, weight: .bold))
                .foregroundStyle(Theme.Colors.secondaryText)
                .padding(.bottom, Theme.Spacing.sm)
        }
        .frame(maxWidth: .infinity)
        .threeMustsCard(padding: 0)
    }

    // MARK: - Metadata Chips

    private var chipsRow: some View {
        var tags: [String] = []
        if let diff = exercise.difficultyLabel(language: store.language) {
            tags.append(diff)
        }
        if let block {
            tags.append(block.displayName(language: store.language))
        } else {
            tags.append(Must.stretch.displayName(language: store.language))
        }
        if let loadLabel = exercise.loadLabel(language: store.language) {
            tags.append(loadLabel)
        }

        return WrappingFlowLayout(spacing: Theme.Spacing.sm) {
            if !tags.isEmpty {
                Text(tags.joined(separator: " · "))
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(accentTextColor)
                    .padding(.horizontal, Theme.Spacing.md)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(accentColor.opacity(0.14)))
            }

            if exercise.standing == true {
                HStack(spacing: 5) {
                    Image(systemName: "figure.stand")
                        .font(.caption.weight(.semibold))
                    Text("Standing")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                }
                .foregroundStyle(Theme.Colors.primaryText)
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, 6)
                .background(Capsule().fill(Theme.Colors.surface))
            }
        }
    }

    // MARK: - Unilateral Callout

    private var unilateralCallout: some View {
        let half = targetReps / 2
        return HStack(spacing: Theme.Spacing.md) {
            Image(systemName: "arrow.left.and.right")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(accentTextColor)

            Text("Both sides count together: \(targetReps) = \(half) left + \(half) right.")
                .font(Theme.Typography.roundedBody)
                .roundedDigits()
                .foregroundStyle(Theme.Colors.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                .fill(accentColor.opacity(0.12))
        )
    }

    // MARK: - How To Card

    private func howToCard(steps: [String]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("How to do it")
                .font(Theme.Typography.cardTitle)
                .foregroundStyle(Theme.Colors.primaryText)

            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .top, spacing: Theme.Spacing.md) {
                        Text("\(index + 1)")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(accentTextColor)
                            .frame(width: 28, alignment: .leading)

                        Text(step)
                            .font(Theme.Typography.body)
                            .foregroundStyle(Theme.Colors.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .threeMustsCard()
        }
    }

    // MARK: - Tips Card

    private func tipsCard(tips: [String]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Tips")
                .font(Theme.Typography.cardTitle)
                .foregroundStyle(Theme.Colors.primaryText)

            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                ForEach(Array(tips.enumerated()), id: \.offset) { _, tip in
                    HStack(alignment: .top, spacing: Theme.Spacing.md) {
                        Image(systemName: "lightbulb.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.Colors.streak)
                            .padding(.top, 2)

                        Text(tip)
                            .font(Theme.Typography.body)
                            .foregroundStyle(Theme.Colors.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .threeMustsCard()
        }
    }

    // MARK: - Muscles Section

    private func musclesSection(primary: [String], secondary: [String]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Muscles")
                .font(Theme.Typography.cardTitle)
                .foregroundStyle(Theme.Colors.primaryText)

            WrappingFlowLayout(spacing: Theme.Spacing.sm) {
                ForEach(primary, id: \.self) { muscleId in
                    Text(MuscleFormatter.displayName(for: muscleId, language: store.language))
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, Theme.Spacing.md)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(accentColor))
                }

                ForEach(secondary, id: \.self) { muscleId in
                    Text(MuscleFormatter.displayName(for: muscleId, language: store.language))
                        .font(.system(.subheadline, design: .rounded, weight: .medium))
                        .foregroundStyle(Theme.Colors.primaryText)
                        .padding(.horizontal, Theme.Spacing.md)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Theme.Colors.surface))
                        .overlay(
                            Capsule()
                                .strokeBorder(Theme.Colors.secondaryText.opacity(0.42), lineWidth: 1)
                        )
                }
            }
        }
    }

    // MARK: - Earlier Reps Note & Swap

    private func earlierRepsBanner(_ breakdown: [(exerciseName: String, reps: Int)]) -> some View {
        let summary = breakdown.map {
            L10n.format("%lld reps logged earlier today on %@", language: store.language, $0.reps, $0.exerciseName)
        }.joined(separator: " · ")

        return HStack(spacing: Theme.Spacing.md) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(accentTextColor)

            Text(summary)
                .font(Theme.Typography.roundedBody)
                .roundedDigits()
                .foregroundStyle(Theme.Colors.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                .fill(accentColor.opacity(0.12))
        )
        .accessibilityIdentifier("earlier_reps_note")
    }

    private func swapExerciseButton(block: Block) -> some View {
        Button {
            Haptics.impact(.light)
            showSwapSheet = true
        } label: {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 16, weight: .semibold))
                Text("Swap exercise")
                    .font(.system(.body, design: .rounded, weight: .semibold))

                Spacer()

                Text("3 alternatives")
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(accentTextColor)
                    .padding(.horizontal, Theme.Spacing.sm)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(accentColor.opacity(0.14)))
            }
            .foregroundStyle(Theme.Colors.primaryText)
            .padding(.horizontal, Theme.Spacing.lg)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)
            .background(Capsule().fill(Theme.Colors.surface))
            .overlay(
                Capsule()
                    .strokeBorder(accentColor.opacity(0.35), lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .padding(.top, Theme.Spacing.xs)
        .accessibilityIdentifier("swap_exercise_button")
        .accessibilityLabel(Text("Swap \(block.displayName(language: store.language)) exercise"))
    }
}

// MARK: - Crossfade Start <-> Peak Animator

private struct CrossfadeMovementView: View {
    let startPath: String
    let peakPath: String
    let accentColor: Color

    @State private var showPeak = false

    var body: some View {
        VStack(spacing: Theme.Spacing.sm) {
            ZStack {
                CachedExerciseImage(
                    relativePath: startPath,
                    fallbackSymbol: Theme.Symbols.move,
                    accentColor: accentColor,
                    contentMode: .fit
                )
                .opacity(showPeak ? 0.0 : 1.0)

                CachedExerciseImage(
                    relativePath: peakPath,
                    fallbackSymbol: Theme.Symbols.move,
                    accentColor: accentColor,
                    contentMode: .fit
                )
                .opacity(showPeak ? 1.0 : 0.0)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 168)
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.top, Theme.Spacing.sm)

            Text(LocalizedStringKey(showPeak ? "Peak" : "Start"))
                .font(.system(.caption, design: .rounded, weight: .bold))
                .foregroundStyle(Theme.Colors.secondaryText)
                .padding(.bottom, Theme.Spacing.sm)
        }
        .frame(maxWidth: .infinity)
        .threeMustsCard(padding: 0)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.1))
                guard !Task.isCancelled else { break }
                withAnimation(.easeInOut(duration: 0.55)) {
                    showPeak.toggle()
                }
            }
        }
    }
}

// MARK: - Wrapping Flow Layout

struct WrappingFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX + size.width > maxWidth && currentX > 0 {
                currentX = 0
                currentY += rowHeight + spacing
                rowHeight = 0
            }
            currentX += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            totalWidth = max(totalWidth, currentX - spacing)
        }

        return CGSize(width: proposal.width ?? totalWidth, height: currentY + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX + size.width > bounds.maxX && currentX > bounds.minX {
                currentX = bounds.minX
                currentY += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: currentX, y: currentY), proposal: ProposedViewSize(size))
            currentX += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
