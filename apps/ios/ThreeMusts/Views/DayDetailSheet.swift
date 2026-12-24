import SwiftUI
import ThreeMustsKit

struct DayDetailSheet: View {
    let localDate: String

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var plan: CachedPlanRecord?
    @State private var selectedAddBlock: Block = .legs
    @State private var stepperReps: Int = 10

    private var isToday: Bool {
        localDate == store.todayDate
    }

    private var isPastDay: Bool {
        localDate < store.todayDate
    }

    private var isFutureDay: Bool {
        localDate > store.todayDate
    }

    var body: some View {
        let entries = store.dayEntries(for: localDate)
        let eval = dayEvaluation(entries: entries)

        ZStack {
            Theme.Colors.background
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    headerRow(eval: eval)

                    if isPastDay {
                        lockedBanner
                    } else if isFutureDay {
                        futurePlanBanner
                    }

                    targetsAndStatusCard(eval: eval)

                    moveSection(eval: eval, repEntries: entries.reps)

                    if isToday {
                        addChunkCard
                    }

                    stretchSection(eval: eval, sessions: entries.stretches)

                    meditateSection(eval: eval, sessions: entries.meditations)
                }
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.top, Theme.Spacing.lg)
                .padding(.bottom, Theme.Spacing.xxl)
            }
        }
        .task(id: localDate) {
            plan = store.plan(for: localDate)
            if plan == nil {
                plan = await store.ensurePlanLoaded(for: localDate)
            }
        }
    }

    // MARK: - Header & Banners

    private func headerRow(eval: DayEvaluation) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            VStack(alignment: .leading, spacing: 4) {
                Text(DateCutoff.formattedHeaderDate(for: localDate, locale: L10n.locale(for: store.language)))
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.Colors.primaryText)
                    .accessibilityIdentifier("day_detail_title")

                HStack(spacing: Theme.Spacing.sm) {
                    Group {
                        if eval.complete {
                            Text("All 3 musts done")
                        } else {
                            Text("\(eval.mustsDone) of 3 musts done")
                        }
                    }
                        .font(.system(.caption, design: .rounded, weight: .bold))
                        .foregroundStyle(eval.complete ? Theme.Colors.move : Theme.Colors.secondaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill(
                                eval.complete ? Theme.Colors.move.opacity(0.14) : Theme.Colors.surface
                            )
                        )

                    if isToday {
                        Text("Editable today")
                            .font(.system(.caption, design: .rounded, weight: .semibold))
                            .foregroundStyle(Theme.Colors.meditate)
                    }
                }
            }

            Spacer()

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
            .accessibilityLabel(Text("Close day detail"))
            .accessibilityIdentifier("day_detail_close_button")
        }
    }

    private var lockedBanner: some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: "lock.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.Colors.secondaryText)

            Text("Days lock at midnight.")
                .font(Theme.Typography.roundedBody)
                .foregroundStyle(Theme.Colors.secondaryText)

            Spacer()
        }
        .padding(Theme.Spacing.md)
        .threeMustsCard(padding: 0)
        .accessibilityIdentifier("day_locked_banner")
    }

    private var futurePlanBanner: some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.Colors.meditate)

            Text("Upcoming day plan. Logging opens on this calendar day.")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.secondaryText)

            Spacer()
        }
        .padding(Theme.Spacing.md)
        .threeMustsCard(padding: 0)
    }

    // MARK: - Targets & 3 Musts Summary

    private func targetsAndStatusCard(eval: DayEvaluation) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Musts & Targets")
                .font(Theme.Typography.cardTitle)
                .foregroundStyle(Theme.Colors.primaryText)

            mustStatusRow(
                title: "Stretch",
                symbol: Theme.Symbols.stretch,
                color: Theme.Colors.stretch,
                valueText: "\(formatMinutesSeconds(eval.stretch.bestSeconds)) / \(formatMinutesSeconds(eval.stretch.targetSeconds))",
                done: eval.stretch.done
            )

            mustStatusRow(
                title: "Meditate",
                symbol: Theme.Symbols.meditate,
                color: Theme.Colors.meditate,
                valueText: "\(formatMinutesSeconds(eval.meditate.bestSeconds)) / \(formatMinutesSeconds(eval.meditate.targetSeconds))",
                done: eval.meditate.done
            )

            mustStatusRow(
                title: "Move",
                symbol: Theme.Symbols.move,
                color: Theme.Colors.move,
                valueText: "\(eval.move.totalReps) / \(eval.move.targetReps * 3) (\(eval.move.targetReps)/block)",
                done: eval.move.done
            )
        }
        .threeMustsCard()
    }

    private func mustStatusRow(
        title: LocalizedStringKey,
        symbol: String,
        color: Color,
        valueText: LocalizedStringKey,
        done: Bool
    ) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: done ? "checkmark.circle.fill" : symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 24)

            Text(title)
                .font(Theme.Typography.roundedBody)
                .foregroundStyle(Theme.Colors.primaryText)

            Spacer()

            Text(valueText)
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .roundedDigits()
                .foregroundStyle(done ? color : Theme.Colors.secondaryText)
        }
    }

    // MARK: - Move Section + Rep Chunks

    private func moveSection(eval: DayEvaluation, repEntries: [RepEntryRecord]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                Text("Move")
                    .font(Theme.Typography.cardTitle)
                    .foregroundStyle(Theme.Colors.primaryText)
                Spacer()
                Text("\(eval.move.totalReps) / \(eval.move.targetReps * 3)")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .roundedDigits()
                    .foregroundStyle(eval.move.done ? Theme.Colors.move : Theme.Colors.secondaryText)
            }

            // Per-block totals with exercise name from the day's plan
            VStack(spacing: Theme.Spacing.sm) {
                ForEach(Block.allCases, id: \.self) { block in
                    let exId = plan?.exerciseId(for: block)
                    let exName = exId.flatMap { store.catalogueExercise(id: $0)?.localizedName(language: store.language) }
                        ?? block.displayName(language: store.language)
                    let reps = eval.move.reps(for: block)
                    let target = eval.move.targetReps
                    let tint = Theme.Colors.color(for: block)

                    HStack(spacing: Theme.Spacing.sm) {
                        Circle().fill(tint).frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(block.displayName(language: store.language))
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Theme.Colors.textColor(for: block))
                            Text(exName)
                                .font(Theme.Typography.roundedBody)
                                .foregroundStyle(Theme.Colors.primaryText)
                        }
                        Spacer()
                        Text("\(reps)/\(target)")
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .roundedDigits()
                            .foregroundStyle(reps >= target ? Theme.Colors.textColor(for: block) : Theme.Colors.secondaryText)
                    }
                    .padding(.vertical, 4)
                }
            }

            Divider()

            if repEntries.isEmpty {
                Text("No rep chunks logged.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.secondaryText)
            } else {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    Text(isToday ? LocalizedStringKey("Chunks (swipe left to delete)") : LocalizedStringKey("Chunks"))
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.secondaryText)

                    ForEach(repEntries, id: \.id) { entry in
                        RepChunkRow(
                            entry: entry,
                            exerciseName: store.catalogueExercise(id: entry.exerciseId)?.localizedName(language: store.language) ?? entry.block.displayName(language: store.language),
                            language: store.language,
                            isEditable: isToday
                        ) {
                            Haptics.impact(.light)
                            store.deleteRepEntry(entry)
                        }
                    }
                }
            }
        }
        .threeMustsCard()
    }

    // MARK: - Today Add Chunk via Stepper

    private var addChunkCard: some View {
        let tint = Theme.Colors.color(for: selectedAddBlock)
        let textTint = Theme.Colors.textColor(for: selectedAddBlock)

        return VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Add chunk")
                .font(Theme.Typography.cardTitle)
                .foregroundStyle(Theme.Colors.primaryText)

            HStack(spacing: Theme.Spacing.sm) {
                ForEach(Block.allCases, id: \.self) { block in
                    let selected = selectedAddBlock == block
                    let bTint = Theme.Colors.color(for: block)
                    Button {
                        selectedAddBlock = block
                        Haptics.impact(.light)
                    } label: {
                        Text(block.displayName(language: store.language))
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .foregroundStyle(selected ? .white : Theme.Colors.primaryText)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 44)
                            .background(Capsule().fill(selected ? bTint : Theme.Colors.surfaceSubtle))
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: Theme.Spacing.md) {
                Stepper(value: $stepperReps, in: 1...200, step: 5) {
                    HStack(spacing: 6) {
                        Text("+\(stepperReps)")
                            .font(.system(.title2, design: .rounded, weight: .bold))
                            .roundedDigits()
                            .foregroundStyle(textTint)
                        Text("reps")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Colors.secondaryText)
                    }
                }
                .accessibilityIdentifier("day_detail_stepper")

                Button {
                    Haptics.impact(.medium)
                    store.logReps(block: selectedAddBlock, reps: stepperReps)
                } label: {
                    Text("Add")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, Theme.Spacing.xl)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(tint))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("day_detail_add_chunk_button")
            }
        }
        .threeMustsCard()
    }

    // MARK: - Stretch & Meditate Session Lists

    private func stretchSection(eval: DayEvaluation, sessions: [StretchSessionRecord]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Text("Stretch")
                    .font(Theme.Typography.cardTitle)
                    .foregroundStyle(Theme.Colors.primaryText)
                Spacer()
                Text("Set \(plan?.stretchSet ?? DateCutoff.stretchSetForDate(localDate))")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.stretch)
            }

            if sessions.isEmpty {
                Text("No stretch sessions logged.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.secondaryText)
            } else {
                ForEach(sessions, id: \.id) { session in
                    HStack {
                        Image(systemName: Theme.Symbols.stretch)
                            .foregroundStyle(Theme.Colors.stretch)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Set \(session.setName) · \(formatMinutesSeconds(session.activeSeconds)) active")
                                .font(Theme.Typography.roundedBody)
                                .roundedDigits()
                                .foregroundStyle(Theme.Colors.primaryText)
                            Text(formattedTime(session.startedAt, tzId: session.timezone))
                                .font(.caption)
                                .roundedDigits()
                                .foregroundStyle(Theme.Colors.secondaryText)
                        }
                        Spacer()
                        if session.activeSeconds >= eval.stretch.targetSeconds {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundStyle(Theme.Colors.stretch)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .threeMustsCard()
    }

    private func meditateSection(eval: DayEvaluation, sessions: [MeditationSessionRecord]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Meditate")
                .font(Theme.Typography.cardTitle)
                .foregroundStyle(Theme.Colors.primaryText)

            if sessions.isEmpty {
                Text("No meditation sessions logged.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.secondaryText)
            } else {
                ForEach(sessions, id: \.id) { session in
                    HStack {
                        Image(systemName: session.practice.symbolName)
                            .foregroundStyle(Theme.Colors.meditate)
                        VStack(alignment: .leading, spacing: 2) {
                            let practiceName = store.catalogue?.meditations.practices?
                                .first { $0.id == session.practice.rawValue }?
                                .localizedName(language: store.language)
                                ?? session.practice.displayName(language: store.language)
                            Text("\(practiceName) · \(formatMinutesSeconds(session.seconds))")
                                .font(Theme.Typography.roundedBody)
                                .roundedDigits()
                                .foregroundStyle(Theme.Colors.primaryText)
                            Text(formattedTime(session.startedAt, tzId: session.timezone))
                                .font(.caption)
                                .roundedDigits()
                                .foregroundStyle(Theme.Colors.secondaryText)
                        }
                        Spacer()
                        if session.seconds >= eval.meditate.targetSeconds {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundStyle(Theme.Colors.meditate)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .threeMustsCard()
    }

    // MARK: - Helpers

    private func dayEvaluation(entries: (reps: [RepEntryRecord], stretches: [StretchSessionRecord], meditations: [MeditationSessionRecord])) -> DayEvaluation {
        if isToday {
            return store.evaluation
        }
        let targets = plan?.targets ?? DayTargets()
        return DayRules.evaluateDay(
            localDate: localDate,
            targets: targets,
            repEntries: entries.reps.map {
                RepEventInput(localDate: $0.localDate, block: $0.block, exerciseId: $0.exerciseId, reps: $0.reps, isDeleted: false)
            },
            stretchSessions: entries.stretches.map {
                StretchEventInput(localDate: $0.localDate, activeSeconds: $0.activeSeconds, isDeleted: false)
            },
            meditationSessions: entries.meditations.map {
                MeditationEventInput(localDate: $0.localDate, seconds: $0.seconds, isDeleted: false)
            }
        )
    }

    private func formatMinutesSeconds(_ totalSeconds: Int) -> String {
        DayRules.formattedClockDuration(totalSeconds, locale: L10n.locale(for: store.language))
    }

    private func formattedTime(_ date: Date, tzId: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = L10n.locale(for: store.language)
        formatter.timeZone = TimeZone(identifier: tzId) ?? .current
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}

// MARK: - Swipeable Rep Chunk Row

private struct RepChunkRow: View {
    let entry: RepEntryRecord
    let exerciseName: String
    let language: String
    let isEditable: Bool
    let onDelete: () -> Void

    @State private var swipeOffset: CGFloat = 0

    var body: some View {
        let tint = Theme.Colors.color(for: entry.block)
        let textTint = Theme.Colors.textColor(for: entry.block)

        ZStack(alignment: .trailing) {
            if isEditable {
                Button(role: .destructive) {
                    onDelete()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "trash.fill")
                        Text("Delete")
                            .font(.system(.caption, design: .rounded, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, Theme.Spacing.md)
                    .frame(height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                            .fill(Theme.Colors.stretch)
                    )
                }
                .buttonStyle(.plain)
                .opacity(swipeOffset < -10 ? 1 : 0)
            }

            HStack(spacing: Theme.Spacing.md) {
                Text("+\(entry.reps)")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .roundedDigits()
                    .foregroundStyle(textTint)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(tint.opacity(0.14)))

                VStack(alignment: .leading, spacing: 1) {
                    Text(exerciseName)
                        .font(.system(.subheadline, design: .rounded, weight: .medium))
                        .foregroundStyle(Theme.Colors.primaryText)
                    Text("\(formattedTime(entry.occurredAt, tzId: entry.timezone)) · \(entry.device == "watch" ? "Watch" : "iPhone")")
                        .font(.caption2)
                        .roundedDigits()
                        .foregroundStyle(Theme.Colors.secondaryText)
                }

                Spacer()

                if isEditable {
                    Button {
                        onDelete()
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.Colors.secondaryText)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Delete \(entry.reps) reps chunk"))
                    .accessibilityIdentifier("delete_chunk_\(entry.id.uuidString)")
                }
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                    .fill(Theme.Colors.surfaceSubtle.opacity(0.75))
            )
            .offset(x: swipeOffset)
            .gesture(
                isEditable ? DragGesture(minimumDistance: 16)
                    .onChanged { value in
                        if value.translation.width < 0 {
                            swipeOffset = max(-100, value.translation.width)
                        }
                    }
                    .onEnded { value in
                        withAnimation(.snappy(duration: 0.22)) {
                            if value.translation.width < -75 {
                                swipeOffset = -92
                            } else {
                                swipeOffset = 0
                            }
                        }
                    }
                : nil
            )
        }
    }

    private func formattedTime(_ date: Date, tzId: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = L10n.locale(for: language)
        formatter.timeZone = TimeZone(identifier: tzId) ?? .current
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
