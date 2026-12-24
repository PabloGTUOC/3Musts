import SwiftUI
import ThreeMustsKit

private struct SelectedDayItem: Identifiable {
    let id: String
    var localDate: String { id }
}

struct HistoryView: View {
    @Environment(AppStore.self) private var store

    @State private var displayedYear: Int
    @State private var displayedMonth: Int
    @State private var evaluations: [String: DayEvaluation] = [:]
    @State private var selectedDay: SelectedDayItem?

    private var weekdayLabels: [String] {
        let formatter = DateFormatter()
        formatter.locale = L10n.locale(for: store.language)
        let symbols = formatter.shortWeekdaySymbols ?? ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        guard symbols.count == 7 else {
            return ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        }
        return [1, 2, 3, 4, 5, 6, 0].map {
            symbols[$0].replacingOccurrences(of: ".", with: "")
        }
    }

    init() {
        let now = Date()
        let cal = Calendar.current
        _displayedYear = State(initialValue: cal.component(.year, from: now))
        _displayedMonth = State(initialValue: cal.component(.month, from: now))
    }

    private var monthKey: String {
        String(format: "%04d-%02d", displayedYear, displayedMonth)
    }

    var body: some View {
        ZStack {
            Theme.Colors.background
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: Theme.Spacing.md) {
                    headerView

                    streaksCard

                    calendarCard
                }
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.top, Theme.Spacing.xs)
                .padding(.bottom, Theme.Spacing.xxl)
            }
            .refreshable {
                await store.syncNow()
                evaluations = await store.fetchMonthHistory(year: displayedYear, month: displayedMonth)
            }
        }
        .task(id: monthKey) {
            evaluations = store.cachedMonthEvaluations(year: displayedYear, month: displayedMonth)
            evaluations = await store.fetchMonthHistory(year: displayedYear, month: displayedMonth)
        }
        .onChange(of: store.evaluation) { _, _ in
            evaluations = store.cachedMonthEvaluations(year: displayedYear, month: displayedMonth)
        }
        .sheet(item: $selectedDay) { item in
            DayDetailSheet(localDate: item.localDate)
                .environment(store)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Header

    private var headerView: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                SyncStatusBadge(
                    isOffline: store.isOffline,
                    pendingSyncCount: store.pendingSyncCount,
                    isSyncingNow: store.isSyncingNow
                )

                Text("History")
                    .font(Theme.Typography.screenTitle)
                    .foregroundStyle(Theme.Colors.primaryText)
                    .accessibilityIdentifier("history_title")
            }

            Spacer()

            Button {
                selectedDay = SelectedDayItem(id: store.todayDate)
            } label: {
                Text("Edit today")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(Theme.Colors.meditate)
                    .padding(.horizontal, Theme.Spacing.md)
                    .frame(minHeight: 44)
                    .background(Capsule().fill(Theme.Colors.surface))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("history_edit_today_button")
        }
    }

    // MARK: - Streaks Card

    private var streaksCard: some View {
        let streaks = store.allStreaks

        return VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: Theme.Symbols.streak)
                        .foregroundStyle(Theme.Colors.streak)
                    Text("Streaks")
                        .font(Theme.Typography.cardTitle)
                        .foregroundStyle(Theme.Colors.primaryText)
                }
                Spacer()
                Text("Current · Best")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.secondaryText)
            }

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: Theme.Spacing.sm),
                    GridItem(.flexible(), spacing: Theme.Spacing.sm)
                ],
                spacing: Theme.Spacing.sm
            ) {
                streakTile(
                    title: "Overall",
                    symbol: Theme.Symbols.streak,
                    color: Theme.Colors.streak,
                    counts: streaks.overall
                )
                streakTile(
                    title: "Stretch",
                    symbol: Theme.Symbols.stretch,
                    color: Theme.Colors.stretch,
                    counts: streaks.stretch
                )
                streakTile(
                    title: "Meditate",
                    symbol: Theme.Symbols.meditate,
                    color: Theme.Colors.meditate,
                    counts: streaks.meditate
                )
                streakTile(
                    title: "Move",
                    symbol: Theme.Symbols.move,
                    color: Theme.Colors.move,
                    counts: streaks.move
                )
            }
        }
        .threeMustsCard()
    }

    private func streakTile(title: LocalizedStringKey, symbol: String, color: Color, counts: StreakCounts) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 28, height: 28)
                .background(Circle().fill(color.opacity(0.14)))

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.secondaryText)

                HStack(spacing: 4) {
                    Text("\(counts.current)d")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .roundedDigits()
                        .foregroundStyle(Theme.Colors.primaryText)
                    Text("· \(counts.best)d")
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .roundedDigits()
                        .foregroundStyle(Theme.Colors.secondaryText)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                .fill(Theme.Colors.surfaceSubtle.opacity(0.75))
        )
    }

    // MARK: - Month Calendar Card

    private var calendarCard: some View {
        let cells = calendarCells()

        return VStack(spacing: Theme.Spacing.md) {
            // Month navigation header
            HStack {
                Button {
                    shiftMonth(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.Colors.primaryText)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Theme.Colors.surfaceSubtle))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Previous month"))

                Spacer()

                Text(monthTitle)
                    .font(Theme.Typography.cardTitle)
                    .foregroundStyle(Theme.Colors.primaryText)
                    .accessibilityIdentifier("history_month_title")

                Spacer()

                Button {
                    shiftMonth(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.Colors.primaryText)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Theme.Colors.surfaceSubtle))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Next month"))
            }

            // Weekday header
            HStack(spacing: 4) {
                ForEach(weekdayLabels, id: \.self) { label in
                    Text(label)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.Colors.secondaryText)
                        .frame(maxWidth: .infinity)
                }
            }

            // Custom calendar grid
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7),
                spacing: 6
            ) {
                ForEach(cells) { cell in
                    if let dayNumber = cell.dayNumber, let localDate = cell.localDate {
                        dayCell(dayNumber: dayNumber, localDate: localDate)
                    } else {
                        Color.clear
                            .frame(height: 52)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 36, coordinateSpace: .local)
                    .onEnded { value in
                        if value.translation.width < -40 {
                            shiftMonth(by: 1)
                        } else if value.translation.width > 40 {
                            shiftMonth(by: -1)
                        }
                    }
            )

            // Legend
            HStack(spacing: Theme.Spacing.lg) {
                legendDot(color: Theme.Colors.stretch, label: "Stretch")
                legendDot(color: Theme.Colors.meditate, label: "Meditate")
                legendDot(color: Theme.Colors.move, label: "Move")
            }
            .padding(.top, Theme.Spacing.xs)
        }
        .threeMustsCard()
    }

    private func dayCell(dayNumber: Int, localDate: String) -> some View {
        let isToday = localDate == store.todayDate
        let isFuture = localDate > store.todayDate
        let isBeforeHistory = localDate < store.firstTrackedDate
        let eval = evaluations[localDate]
        let stretchDone = eval?.stretch.done ?? false
        let meditateDone = eval?.meditate.done ?? false
        let moveDone = eval?.move.done ?? false
        let allDone = eval?.complete ?? false

        return Button {
            Haptics.impact(.light)
            selectedDay = SelectedDayItem(id: localDate)
        } label: {
            VStack(spacing: 5) {
                Text("\(dayNumber)")
                    .font(.system(size: 14, weight: isToday || allDone ? .bold : .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(
                        (isFuture || isBeforeHistory)
                            ? Theme.Colors.secondaryText.opacity(0.38)
                            : Theme.Colors.primaryText
                    )

                if isBeforeHistory || isFuture {
                    Color.clear
                        .frame(height: 6)
                } else {
                    HStack(spacing: 3) {
                        mustDot(done: stretchDone, color: Theme.Colors.stretch)
                        mustDot(done: meditateDone, color: Theme.Colors.meditate)
                        mustDot(done: moveDone, color: Theme.Colors.move)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        allDone
                            ? Theme.Colors.move.opacity(0.12)
                            : (isToday
                                ? Theme.Colors.surfaceSubtle
                                : ((isBeforeHistory || isFuture)
                                    ? Theme.Colors.surfaceSubtle.opacity(0.24)
                                    : Theme.Colors.surfaceSubtle.opacity(0.45)))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isToday ? Theme.Colors.primaryText : Color.clear,
                        lineWidth: isToday ? 1.8 : 0
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("history_day_\(localDate)")
        .accessibilityLabel(
            isBeforeHistory
                ? Text("\(localDate), before account history")
                : Text("\(localDate), \(eval?.mustsDone ?? 0) of 3 musts done")
        )
    }

    private func mustDot(done: Bool, color: Color) -> some View {
        Circle()
            .fill(done ? color : color.opacity(0.20))
            .frame(width: 6, height: 6)
    }

    private func legendDot(color: Color, label: LocalizedStringKey) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(Theme.Colors.secondaryText)
        }
    }

    // MARK: - Calendar Helpers

    private struct CalendarCell: Identifiable {
        let id: String
        let dayNumber: Int?
        let localDate: String?
    }

    private var monthTitle: String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let comps = DateComponents(year: displayedYear, month: displayedMonth, day: 1, hour: 12)
        guard let date = cal.date(from: comps) else { return monthKey }
        let formatter = DateFormatter()
        formatter.locale = L10n.locale(for: store.language)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.formattingContext = .standalone
        formatter.setLocalizedDateFormatFromTemplate("LLLLyyyy")
        let raw = formatter.string(from: date)
        guard let first = raw.first else { return raw }
        return String(first).uppercased(with: formatter.locale) + raw.dropFirst()
    }

    private func shiftMonth(by delta: Int) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let comps = DateComponents(year: displayedYear, month: displayedMonth, day: 1, hour: 12)
        guard let base = cal.date(from: comps),
              let shifted = cal.date(byAdding: .month, value: delta, to: base) else {
            return
        }
        withAnimation(.snappy(duration: 0.22)) {
            displayedYear = cal.component(.year, from: shifted)
            displayedMonth = cal.component(.month, from: shifted)
        }
        Haptics.impact(.light)
    }

    private func calendarCells() -> [CalendarCell] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let comps = DateComponents(year: displayedYear, month: displayedMonth, day: 1, hour: 12)
        guard let firstDay = cal.date(from: comps),
              let range = cal.range(of: .day, in: .month, for: firstDay) else {
            return []
        }

        // Convert Swift weekday (1=Sun..7=Sat) to 0-based Monday-first offset (0=Mon..6=Sun)
        let firstWeekday = cal.component(.weekday, from: firstDay)
        let leadingBlanks = (firstWeekday + 5) % 7

        var cells: [CalendarCell] = []
        for idx in 0..<leadingBlanks {
            cells.append(CalendarCell(id: "blank-\(idx)", dayNumber: nil, localDate: nil))
        }
        for day in range {
            let localDate = String(format: "%04d-%02d-%02d", displayedYear, displayedMonth, day)
            cells.append(CalendarCell(id: localDate, dayNumber: day, localDate: localDate))
        }
        return cells
    }
}
