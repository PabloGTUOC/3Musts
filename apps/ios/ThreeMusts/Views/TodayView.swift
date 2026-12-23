import SwiftUI
import ThreeMustsKit

private struct ExerciseDetailSelection: Identifiable {
    let id = UUID()
    let exercise: CatalogueExercise
    let block: Block
}

struct TodayView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var selectedBlock: Block = .legs
    @State private var hasInitializedBlock = false
    @State private var showCustomRepSheet = false
    @State private var showStretchPlayer = false
    @State private var showMeditationFlow = false
    @State private var detailSelection: ExerciseDetailSelection?
    @State private var selectedPractice: MeditationPracticeKind = .breathCounting

    @State private var repPulse = 0
    @State private var completionPulse = 0

    var body: some View {
        ZStack {
            Theme.Colors.background
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: Theme.Spacing.md) {
                    headerView

                    if store.shouldPromptNotificationPermission {
                        notificationExplainerCard
                    }

                    if let banner = store.rejectedBanners.first {
                        rejectedBannerView(banner)
                    }

                    dayHeroCard

                    moveCard

                    stretchAndMeditateSection
                }
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.top, Theme.Spacing.xs)
                .padding(.bottom, Theme.Spacing.xl)
            }
            .refreshable {
                await store.syncNow()
            }
        }
        .onAppear {
            selectDefaultBlockIfNeeded()
        }
        .onChange(of: store.evaluation) { oldVal, newVal in
            if (!oldVal.move.done && newVal.move.done)
                || (!oldVal.stretch.done && newVal.stretch.done)
                || (!oldVal.meditate.done && newVal.meditate.done)
                || (!oldVal.complete && newVal.complete) {
                completionPulse += 1
            }
        }
        .sensoryFeedback(.increase, trigger: repPulse)
        .sensoryFeedback(.success, trigger: completionPulse)
        .sheet(item: $detailSelection) { item in
            ExerciseDetailSheet(
                exercise: item.exercise,
                block: item.block,
                accentColor: Theme.Colors.color(for: item.block),
                targetReps: store.evaluation.move.targetReps,
                planDate: store.todayDate,
                allowSwap: true
            )
            .environment(store)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showCustomRepSheet) {
            CustomRepSheet(
                block: selectedBlock,
                exerciseName: store.exercise(for: selectedBlock)?.localizedName(language: store.language) ?? selectedBlock.displayName
            ) { reps in
                logRepsWithFeedback(block: selectedBlock, reps: reps)
            }
            .presentationDetents([.height(310)])
            .presentationDragIndicator(.visible)
        }
        .fullScreenCover(isPresented: $showStretchPlayer) {
            StretchPlayerView(
                setName: store.todayStretchSetName(),
                timeline: store.todayStretchTimeline(),
                targetSeconds: store.evaluation.stretch.targetSeconds
            ) { activeSeconds, startedAt, endedAt in
                store.logStretchSession(
                    setName: store.todayStretchSetName(),
                    activeSeconds: activeSeconds,
                    startedAt: startedAt,
                    endedAt: endedAt
                )
            }
            .environment(store)
        }
        .fullScreenCover(isPresented: $showMeditationFlow) {
            MeditationFlowView(
                targetSeconds: store.evaluation.meditate.targetSeconds,
                breathHolds: store.breathHolds,
                language: store.language,
                catalogue: store.catalogue?.meditations,
                selectedPractice: $selectedPractice
            ) { practice, seconds, startedAt, endedAt in
                store.logMeditationSession(
                    practice: practice,
                    seconds: seconds,
                    startedAt: startedAt,
                    endedAt: endedAt
                )
            }
        }
    }

    // MARK: - Header

    private var headerView: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Theme.Spacing.sm) {
                    Text(DateCutoff.formattedHeaderDate(for: store.todayDate))
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.secondaryText)

                    syncStatusDot
                }

                Text("Today")
                    .font(Theme.Typography.screenTitle)
                    .foregroundStyle(Theme.Colors.primaryText)
                    .accessibilityIdentifier("today_title")
            }

            Spacer()

            HStack(spacing: Theme.Spacing.sm) {
                HStack(spacing: 5) {
                    Image(systemName: Theme.Symbols.streak)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.Colors.streak)

                    Text("\(store.streakCurrent)")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.Colors.streakText)
                }
                .padding(.horizontal, Theme.Spacing.md)
                .frame(minHeight: 44)
                .background(Capsule().fill(Theme.Colors.surface))
                .accessibilityLabel("Current streak: \(store.streakCurrent) days")
            }
        }
    }

    @ViewBuilder
    private var syncStatusDot: some View {
        Group {
            if store.isOffline && store.pendingSyncCount > 0 {
                HStack(spacing: 4) {
                    Circle().fill(Theme.Colors.streak).frame(width: 6, height: 6)
                    Text("Offline · \(store.pendingSyncCount) to sync")
                        .font(.caption2.weight(.medium))
                        .roundedDigits()
                        .foregroundStyle(Theme.Colors.secondaryText)
                }
            } else if store.isOffline {
                HStack(spacing: 4) {
                    Circle().fill(Theme.Colors.secondaryText).frame(width: 6, height: 6)
                    Text("Offline")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Theme.Colors.secondaryText)
                }
            } else if store.pendingSyncCount > 0 {
                HStack(spacing: 4) {
                    Circle().fill(Theme.Colors.meditate).frame(width: 6, height: 6)
                    Text("\(store.pendingSyncCount) to sync")
                        .font(.caption2.weight(.medium))
                        .roundedDigits()
                        .foregroundStyle(Theme.Colors.secondaryText)
                }
            } else if store.isSyncingNow {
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

    private var notificationExplainerCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: "bell.badge.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Theme.Colors.move)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Workday reminders")
                        .font(Theme.Typography.cardTitle)
                        .foregroundStyle(Theme.Colors.primaryText)
                    Text("Gentle nudges every \(store.settings.nudgeInterval) min while reps remain, with a +10 quick-add action, plus a 20:30 check-in if today is unfinished.")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: Theme.Spacing.sm) {
                Button {
                    Task {
                        let granted = await NotificationManager.shared.requestAuthorization()
                        if granted {
                            await NotificationManager.shared.rescheduleAsync(
                                settings: store.settings,
                                evaluation: store.evaluation
                            )
                        }
                        store.markNotificationPromptHandled()
                    }
                } label: {
                    Text("Enable reminders")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(Theme.Colors.move))
                }
                .buttonStyle(.plain)

                Button {
                    store.markNotificationPromptHandled()
                } label: {
                    Text("Not now")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(Theme.Colors.secondaryText)
                        .padding(.horizontal, Theme.Spacing.lg)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(Theme.Colors.surfaceSubtle))
                }
                .buttonStyle(.plain)
            }
        }
        .threeMustsCard()
    }

    // MARK: - Rejected Banner

    private func rejectedBannerView(_ banner: RejectedEventBannerRecord) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.Colors.stretch)

            VStack(alignment: .leading, spacing: 2) {
                Text("Sync rejected an event (\(banner.reason))")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(Theme.Colors.primaryText)
                if let detail = banner.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.secondaryText)
                } else if banner.reason == "day_locked" {
                    Text("Days lock at midnight local time.")
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.secondaryText)
                }
            }

            Spacer()

            Button {
                store.dismissRejectedBanner(banner)
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.Colors.secondaryText)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss sync warning")
        }
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.vertical, Theme.Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous)
                .fill(Theme.Colors.stretch.opacity(0.14))
        )
    }

    // MARK: - Day Hero

    private var dayHeroCard: some View {
        let stretchProgress = min(
            1.0,
            Double(store.evaluation.stretch.bestSeconds) / Double(max(1, store.evaluation.stretch.targetSeconds))
        )
        let meditateProgress = min(
            1.0,
            Double(store.evaluation.meditate.bestSeconds) / Double(max(1, store.evaluation.meditate.targetSeconds))
        )
        let targetReps = Double(max(1, store.evaluation.move.targetReps))
        let moveProgress = (
            min(1.0, Double(store.evaluation.move.legs) / targetReps) +
            min(1.0, Double(store.evaluation.move.core) / targetReps) +
            min(1.0, Double(store.evaluation.move.upper) / targetReps)
        ) / 3.0

        return HStack(spacing: Theme.Spacing.lg) {
            TripleConcentricRingsView(
                stretchProgress: store.evaluation.stretch.done ? 1.0 : stretchProgress,
                meditateProgress: store.evaluation.meditate.done ? 1.0 : meditateProgress,
                moveProgress: store.evaluation.move.done ? 1.0 : moveProgress,
                mustsDone: store.evaluation.mustsDone
            )

            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                Text(heroMessage)
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .foregroundStyle(Theme.Colors.primaryText)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 6) {
                    heroLegendRow(
                        color: Theme.Colors.stretch,
                        label: "Stretch",
                        done: store.evaluation.stretch.done
                    )
                    heroLegendRow(
                        color: Theme.Colors.meditate,
                        label: "Meditate",
                        done: store.evaluation.meditate.done
                    )
                    heroLegendRow(
                        color: Theme.Colors.move,
                        label: "Move",
                        done: store.evaluation.move.done
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .threeMustsCard()
    }

    private func heroLegendRow(color: Color, label: String, done: Bool) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .font(Theme.Typography.caption)
                .foregroundStyle(done ? Theme.Colors.primaryText : Theme.Colors.secondaryText)
            if done {
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(color)
            }
        }
    }

    private var heroMessage: String {
        switch store.evaluation.mustsDone {
        case 0: return "Fresh day. Start anywhere."
        case 1: return "One down. Keep going."
        case 2: return "Two down, one to go."
        default: return "All three done — see you tomorrow ✓"
        }
    }

    // MARK: - Move Card

    private var moveCard: some View {
        let totalTarget = store.evaluation.move.targetReps * 3
        let totalReps = store.evaluation.move.totalReps
        let selectedExercise = store.exercise(for: selectedBlock)
        let blockColor = Theme.Colors.color(for: selectedBlock)
        let blockTextColor = Theme.Colors.textColor(for: selectedBlock)

        return VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            // Title row
            HStack(alignment: .center) {
                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: Theme.Symbols.move)
                        .font(.system(size: 20, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Theme.Colors.move)

                    Text("Move")
                        .font(Theme.Typography.cardTitle)
                        .foregroundStyle(Theme.Colors.primaryText)
                }

                Spacer()

                Text("\(totalReps) / \(totalTarget)")
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .roundedDigits()
                    .contentTransition(.numericText())
                    .foregroundStyle(store.evaluation.move.done ? Theme.Colors.move : Theme.Colors.secondaryText)
                    .accessibilityIdentifier("move_total_label")
            }

            // Three block tiles side by side
            HStack(spacing: 10) {
                ForEach(Block.allCases, id: \.self) { block in
                    blockTile(block: block)
                }
            }

            // Unilateral cue for selected exercise
            if selectedExercise?.isUnilateral == true {
                let half = store.evaluation.move.targetReps / 2
                HStack(spacing: 6) {
                    Image(systemName: "arrow.left.and.right")
                        .font(.caption.weight(.semibold))
                    Text("Both sides count: \(half) left + \(half) right")
                        .font(Theme.Typography.caption)
                        .roundedDigits()
                }
                .foregroundStyle(blockTextColor)
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, 6)
                .background(Capsule().fill(blockColor.opacity(0.12)))
            }

            // Quick-add row: +5, +10, +20, +25, custom …, undo
            HStack(spacing: 8) {
                ForEach([5, 10, 20, 25], id: \.self) { amount in
                    Button {
                        logRepsWithFeedback(block: selectedBlock, reps: amount)
                    } label: {
                        Text("+\(amount)")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(blockTextColor)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 52)
                            .background(
                                Capsule().fill(blockColor.opacity(0.15))
                            )
                    }
                    .buttonStyle(.plain)
                    .contentShape(Capsule())
                    .accessibilityLabel("Add \(amount) reps to \(selectedBlock.displayName)")
                    .accessibilityIdentifier("quick_add_\(amount)")
                }

                Button {
                    showCustomRepSheet = true
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Theme.Colors.primaryText)
                        .frame(width: 46, height: 52)
                        .background(Capsule().fill(Theme.Colors.surfaceSubtle))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Custom rep count")
                .accessibilityIdentifier("custom_rep_button")

                Button {
                    if store.undoLastRep(block: selectedBlock) {
                        Haptics.impact(.light)
                    }
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(
                            store.canUndo(block: selectedBlock)
                                ? Theme.Colors.primaryText
                                : Theme.Colors.secondaryText.opacity(0.4)
                        )
                        .frame(width: 46, height: 52)
                        .background(Capsule().fill(Theme.Colors.surfaceSubtle))
                }
                .buttonStyle(.plain)
                .disabled(!store.canUndo(block: selectedBlock))
                .accessibilityLabel("Undo last \(selectedBlock.displayName) entry")
            }
        }
        .threeMustsCard()
    }

    private func blockTile(block: Block) -> some View {
        let isSelected = selectedBlock == block
        let exercise = store.exercise(for: block)
        let reps = store.evaluation.move.reps(for: block)
        let target = max(1, store.evaluation.move.targetReps)
        let progress = Double(reps) / Double(target)
        let overflow = max(0, reps - target)
        let tint = Theme.Colors.color(for: block)
        let textTint = Theme.Colors.textColor(for: block)

        return ZStack(alignment: .topTrailing) {
            Button {
                withAnimation(Theme.Motion.ringAnimation(reduceMotion: reduceMotion)) {
                    selectedBlock = block
                }
                Haptics.impact(.light)
            } label: {
                VStack(spacing: Theme.Spacing.sm) {
                    ZStack(alignment: .topLeading) {
                        ZStack {
                            ProgressRingView(
                                progress: progress,
                                color: tint,
                                lineWidth: 6
                            )
                            .frame(width: 68, height: 68)

                            CachedExerciseImage(
                                relativePath: exercise?.primaryThumbnailPath,
                                fallbackSymbol: Theme.Symbols.move,
                                accentColor: tint
                            )
                            .frame(width: 52, height: 52)
                            .clipShape(Circle())
                        }

                        if exercise?.isUnilateral == true {
                            Text("L+R")
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(tint))
                                .offset(x: -4, y: -2)
                        }
                    }

                    Text(exercise?.localizedName(language: store.language) ?? block.displayName)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.Colors.primaryText)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .frame(height: 34, alignment: .top)

                    VStack(spacing: 2) {
                        Text("\(reps)/\(target)")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(reps >= target ? textTint : Theme.Colors.secondaryText)

                        if overflow > 0 {
                            Text("+\(overflow)")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(textTint)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(tint.opacity(0.16)))
                        } else {
                            Text(block.displayName.uppercased())
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.Colors.secondaryText.opacity(0.75))
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .padding(.horizontal, 6)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous)
                        .fill(isSelected ? tint.opacity(0.08) : Theme.Colors.surfaceSubtle.opacity(0.6))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous)
                        .strokeBorder(isSelected ? tint : Color.clear, lineWidth: 2)
                        .allowsHitTesting(false)
                )
                .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
                .scaleEffect(isSelected && !reduceMotion ? 1.02 : 1.0)
            }
            .buttonStyle(.plain)
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.45)
                    .onEnded { _ in
                        openExerciseDetail(for: block)
                    }
            )
            .accessibilityLabel("\(block.displayName): \(reps) of \(target) reps")
            .accessibilityIdentifier("block_\(block.rawValue)")

            if exercise != nil {
                Button {
                    openExerciseDetail(for: block)
                } label: {
                    Image(systemName: "info.circle")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.Colors.secondaryText.opacity(0.85))
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("How to do \(exercise?.localizedName(language: store.language) ?? block.displayName)")
                .accessibilityIdentifier("move_info_\(block.rawValue)")
            }
        }
    }

    private func openExerciseDetail(for block: Block) {
        guard let ex = store.exercise(for: block) else { return }
        Haptics.impact(.light)
        detailSelection = ExerciseDetailSelection(exercise: ex, block: block)
    }

    // MARK: - Stretch & Meditate Cards

    @ViewBuilder
    private var stretchAndMeditateSection: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: Theme.Spacing.md) {
                stretchCard
                meditateCard
            }
        } else {
            HStack(spacing: Theme.Spacing.md) {
                stretchCard
                meditateCard
            }
        }
    }

    private var stretchCard: some View {
        let done = store.evaluation.stretch.done
        let setName = store.todayStretchSetName()
        let subtitle = done
            ? "Done · \(formatDuration(store.evaluation.stretch.bestSeconds))"
            : "Set \(setName) · 10 min"

        return mustActionCard(
            title: "Stretch",
            subtitle: subtitle,
            symbol: done ? "checkmark.seal.fill" : Theme.Symbols.stretch,
            color: Theme.Colors.stretch,
            done: done
        ) {
            showStretchPlayer = true
        }
        .accessibilityIdentifier("stretch_card")
    }

    private var meditateCard: some View {
        let done = store.evaluation.meditate.done
        let minutes = max(1, store.evaluation.meditate.targetSeconds / 60)
        let subtitle = done
            ? "Done · \(formatDuration(store.evaluation.meditate.bestSeconds))"
            : "\(minutes) min · \(selectedPractice.displayName)"

        return mustActionCard(
            title: "Meditate",
            subtitle: subtitle,
            symbol: done ? "checkmark.seal.fill" : Theme.Symbols.meditate,
            color: Theme.Colors.meditate,
            done: done
        ) {
            showMeditationFlow = true
        }
        .accessibilityIdentifier("meditate_card")
    }

    private func mustActionCard(
        title: String,
        subtitle: String,
        symbol: String,
        color: Color,
        done: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                Image(systemName: symbol)
                    .font(.system(size: 28, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(done ? .white : color)

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(Theme.Typography.cardTitle)
                        .foregroundStyle(done ? .white : Theme.Colors.primaryText)

                    Text(subtitle)
                        .font(Theme.Typography.caption)
                        .roundedDigits()
                        .foregroundStyle(done ? .white.opacity(0.9) : Theme.Colors.secondaryText)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: Theme.Spacing.sm)

                if !done {
                    Text("Start")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(color))
                } else {
                    HStack(spacing: 4) {
                        Text("Repeat")
                            .font(.system(.footnote, design: .rounded, weight: .semibold))
                        Image(systemName: "play.fill")
                            .font(.caption2)
                    }
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, Theme.Spacing.md)
                    .frame(minHeight: 44)
                    .background(Capsule().fill(Color.white.opacity(0.18)))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            .threeMustsCard(
                background: done ? color : Theme.Colors.surface
            )
            .overlay(
                Group {
                    if !done {
                        RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [color.opacity(0.18), color.opacity(0.06)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .allowsHitTesting(false)
                    }
                }
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Helpers

    private func logRepsWithFeedback(block: Block, reps: Int) {
        repPulse += 1
        store.logReps(block: block, reps: reps)
    }

    private func selectDefaultBlockIfNeeded() {
        guard !hasInitializedBlock else { return }
        hasInitializedBlock = true
        let target = store.evaluation.move.targetReps
        selectedBlock = Block.allCases.first { store.evaluation.move.reps(for: $0) < target } ?? .legs
    }

    private func formatDuration(_ seconds: Int) -> String {
        let mins = seconds / 60
        let secs = seconds % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

// MARK: - Custom Rep Input Sheet

private struct CustomRepSheet: View {
    let block: Block
    let exerciseName: String
    let onAdd: (Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var repText: String = ""
    @FocusState private var isFocused: Bool

    private var parsedReps: Int? {
        guard let value = Int(repText.trimmingCharacters(in: .whitespaces)), value > 0, value <= 1000 else {
            return nil
        }
        return value
    }

    var body: some View {
        let tint = Theme.Colors.color(for: block)

        VStack(spacing: Theme.Spacing.lg) {
            VStack(spacing: 4) {
                Text("Log \(block.displayName)")
                    .font(Theme.Typography.cardTitle)
                    .foregroundStyle(Theme.Colors.primaryText)
                Text(exerciseName)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.secondaryText)
            }

            TextField("Reps", text: $repText)
                .accessibilityIdentifier("custom_rep_field")
                .keyboardType(.numberPad)
                .focused($isFocused)
                .font(.system(size: 38, weight: .bold, design: .rounded))
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .frame(minHeight: 64)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                        .fill(Theme.Colors.surfaceSubtle)
                )

            Button {
                if let reps = parsedReps {
                    onAdd(reps)
                    dismiss()
                }
            } label: {
                Text(parsedReps.map { "Add +\($0) reps" } ?? "Enter reps")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 54)
                    .background(Capsule().fill(parsedReps != nil ? tint : Theme.Colors.secondaryText.opacity(0.3)))
            }
            .buttonStyle(.plain)
            .disabled(parsedReps == nil)
            .accessibilityIdentifier("custom_rep_submit_button")
        }
        .padding(Theme.Spacing.xl)
        .background(Theme.Colors.background.ignoresSafeArea())
        .onAppear {
            isFocused = true
        }
    }
}
