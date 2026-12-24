import Foundation

public struct DayTargets: Equatable, Sendable {
    public var stretchSeconds: Int
    public var meditateSeconds: Int
    public var moveReps: Int

    public init(stretchSeconds: Int = 540, meditateSeconds: Int = 300, moveReps: Int = 100) {
        self.stretchSeconds = stretchSeconds
        self.meditateSeconds = meditateSeconds
        self.moveReps = moveReps
    }
}

public struct RepEventInput: Equatable, Sendable {
    public var localDate: String
    public var block: Block
    public var exerciseId: String
    public var reps: Int
    public var isDeleted: Bool

    public init(
        localDate: String,
        block: Block,
        exerciseId: String,
        reps: Int,
        isDeleted: Bool = false
    ) {
        self.localDate = localDate
        self.block = block
        self.exerciseId = exerciseId
        self.reps = reps
        self.isDeleted = isDeleted
    }
}

public struct StretchEventInput: Equatable, Sendable {
    public var localDate: String
    public var activeSeconds: Int
    public var isDeleted: Bool

    public init(localDate: String, activeSeconds: Int, isDeleted: Bool = false) {
        self.localDate = localDate
        self.activeSeconds = activeSeconds
        self.isDeleted = isDeleted
    }
}

public struct MeditationEventInput: Equatable, Sendable {
    public var localDate: String
    public var seconds: Int
    public var isDeleted: Bool

    public init(localDate: String, seconds: Int, isDeleted: Bool = false) {
        self.localDate = localDate
        self.seconds = seconds
        self.isDeleted = isDeleted
    }
}

public struct StretchDayStatus: Equatable, Sendable {
    public var done: Bool
    public var bestSeconds: Int
    public var totalSeconds: Int
    public var targetSeconds: Int

    public init(done: Bool, bestSeconds: Int, totalSeconds: Int, targetSeconds: Int) {
        self.done = done
        self.bestSeconds = bestSeconds
        self.totalSeconds = totalSeconds
        self.targetSeconds = targetSeconds
    }
}

public struct MeditateDayStatus: Equatable, Sendable {
    public var done: Bool
    public var bestSeconds: Int
    public var totalSeconds: Int
    public var targetSeconds: Int

    public init(done: Bool, bestSeconds: Int, totalSeconds: Int, targetSeconds: Int) {
        self.done = done
        self.bestSeconds = bestSeconds
        self.totalSeconds = totalSeconds
        self.targetSeconds = targetSeconds
    }
}

public struct MoveDayStatus: Equatable, Sendable {
    public var done: Bool
    public var targetReps: Int
    public var legs: Int
    public var core: Int
    public var upper: Int
    public var totalReps: Int

    public init(done: Bool, targetReps: Int, legs: Int, core: Int, upper: Int) {
        self.done = done
        self.targetReps = targetReps
        self.legs = legs
        self.core = core
        self.upper = upper
        self.totalReps = legs + core + upper
    }

    public func reps(for block: Block) -> Int {
        switch block {
        case .legs: return legs
        case .core: return core
        case .upper: return upper
        }
    }
}

public struct DayEvaluation: Equatable, Sendable {
    public var localDate: String
    public var stretch: StretchDayStatus
    public var meditate: MeditateDayStatus
    public var move: MoveDayStatus
    public var complete: Bool
    public var mustsDone: Int

    public init(
        localDate: String,
        stretch: StretchDayStatus,
        meditate: MeditateDayStatus,
        move: MoveDayStatus,
        complete: Bool,
        mustsDone: Int
    ) {
        self.localDate = localDate
        self.stretch = stretch
        self.meditate = meditate
        self.move = move
        self.complete = complete
        self.mustsDone = mustsDone
    }
}

public struct StreakCounts: Equatable, Sendable {
    public var current: Int
    public var best: Int

    public init(current: Int, best: Int) {
        self.current = current
        self.best = best
    }
}

public struct AllStreaks: Equatable, Sendable {
    public var overall: StreakCounts
    public var stretch: StreakCounts
    public var meditate: StreakCounts
    public var move: StreakCounts

    public init(
        overall: StreakCounts = StreakCounts(current: 0, best: 0),
        stretch: StreakCounts = StreakCounts(current: 0, best: 0),
        meditate: StreakCounts = StreakCounts(current: 0, best: 0),
        move: StreakCounts = StreakCounts(current: 0, best: 0)
    ) {
        self.overall = overall
        self.stretch = stretch
        self.meditate = meditate
        self.move = move
    }
}

public enum DateCutoff {
    private static func utcCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    /// Formats `date` as `YYYY-MM-DD` in `timeZone`.
    public static func localDateString(for date: Date, timeZone: TimeZone) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1)
    }

    /// Mirrors server `isWithinSameDayCutoff`: `occurredAt` must fall on `localDate` in `timeZoneIdentifier`.
    public static func isWithinSameDayCutoff(
        localDate: String,
        timeZoneIdentifier: String,
        occurredAt: Date
    ) -> Bool {
        guard let tz = TimeZone(identifier: timeZoneIdentifier) else {
            return false
        }
        return localDateString(for: occurredAt, timeZone: tz) == localDate
    }

    /// Parses a `YYYY-MM-DD` string into UTC noon Date for safe calendar arithmetic.
    public static func parseDate(_ localDate: String) -> Date? {
        let parts = localDate.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]) else {
            return nil
        }
        var comps = DateComponents()
        comps.calendar = utcCalendar()
        comps.timeZone = TimeZone(secondsFromGMT: 0)
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 12
        return comps.date
    }

    public static func addDays(_ localDate: String, delta: Int) -> String {
        guard let base = parseDate(localDate),
              let shifted = utcCalendar().date(byAdding: .day, value: delta, to: base) else {
            return localDate
        }
        return localDateString(for: shifted, timeZone: TimeZone(secondsFromGMT: 0)!)
    }

    public static func daysBetween(_ fromDate: String, _ toDate: String) -> Int {
        guard let a = parseDate(fromDate), let b = parseDate(toDate) else {
            return 0
        }
        let comps = utcCalendar().dateComponents([.day], from: a, to: b)
        return comps.day ?? 0
    }

    /// Alternates stretch sets A and B by parity of (localDate - 2027-01-01), mirroring backend.
    public static func stretchSetForDate(_ localDate: String) -> String {
        let delta = daysBetween("2027-01-01", localDate)
        return ((delta % 2) + 2) % 2 == 0 ? "A" : "B"
    }

    /// Formats a `YYYY-MM-DD` date into a warm header date like "Wednesday, 23 Dec" (or "miércoles, 24 dic", "Mittwoch, 24. Dez.").
    public static func formattedHeaderDate(for localDate: String, locale: Locale = .current) -> String {
        guard let date = parseDate(localDate) else { return localDate }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMM")
        return formatter.string(from: date)
    }
}

public enum DayRules {
    /// Formats a duration in seconds using locale-aware positional mm:ss formatting (e.g. "9:42").
    public static func formattedClockDuration(_ seconds: Int, locale: Locale = .current) -> String {
        Duration.seconds(max(0, seconds)).formatted(.time(pattern: .minuteSecond).locale(locale))
    }

    /// Formats a minute count with localized abbreviated units (e.g. "5 min" / "5 Min.").
    public static func formattedMinutes(_ minutes: Int, locale: Locale = .current) -> String {
        Duration.seconds(max(0, minutes) * 60).formatted(.units(allowed: [.minutes], width: .abbreviated).locale(locale))
    }
    /// Evaluates completion and totals for a single `localDate`, mirroring backend `evaluateDay`.
    public static func evaluateDay(
        localDate: String,
        targets: DayTargets,
        repEntries: [RepEventInput],
        stretchSessions: [StretchEventInput],
        meditationSessions: [MeditationEventInput]
    ) -> DayEvaluation {
        var bestStretch = 0
        var totalStretch = 0
        for session in stretchSessions where !session.isDeleted && session.localDate == localDate {
            totalStretch += session.activeSeconds
            if session.activeSeconds > bestStretch {
                bestStretch = session.activeSeconds
            }
        }

        var bestMeditate = 0
        var totalMeditate = 0
        for session in meditationSessions where !session.isDeleted && session.localDate == localDate {
            totalMeditate += session.seconds
            if session.seconds > bestMeditate {
                bestMeditate = session.seconds
            }
        }

        var legs = 0
        var core = 0
        var upper = 0
        for entry in repEntries where !entry.isDeleted && entry.localDate == localDate {
            switch entry.block {
            case .legs: legs += entry.reps
            case .core: core += entry.reps
            case .upper: upper += entry.reps
            }
        }

        let stretchDone = bestStretch >= targets.stretchSeconds
        let meditateDone = bestMeditate >= targets.meditateSeconds
        let moveDone = legs >= targets.moveReps && core >= targets.moveReps && upper >= targets.moveReps
        let complete = stretchDone && meditateDone && moveDone
        let mustsDone = (stretchDone ? 1 : 0) + (meditateDone ? 1 : 0) + (moveDone ? 1 : 0)

        return DayEvaluation(
            localDate: localDate,
            stretch: StretchDayStatus(
                done: stretchDone,
                bestSeconds: bestStretch,
                totalSeconds: totalStretch,
                targetSeconds: targets.stretchSeconds
            ),
            meditate: MeditateDayStatus(
                done: meditateDone,
                bestSeconds: bestMeditate,
                totalSeconds: totalMeditate,
                targetSeconds: targets.meditateSeconds
            ),
            move: MoveDayStatus(
                done: moveDone,
                targetReps: targets.moveReps,
                legs: legs,
                core: core,
                upper: upper
            ),
            complete: complete,
            mustsDone: mustsDone
        )
    }

    public static func computeOverallStreak(
        completionByDate: [String: Bool],
        today: String
    ) -> StreakCounts {
        var cursor = (completionByDate[today] == true) ? today : DateCutoff.addDays(today, delta: -1)
        var current = 0
        while completionByDate[cursor] == true {
            current += 1
            cursor = DateCutoff.addDays(cursor, delta: -1)
        }

        let sortedDates = completionByDate.keys.filter { $0 <= today }.sorted()
        var best = 0
        var run = 0
        var prevTrue: String?
        for date in sortedDates where completionByDate[date] == true {
            if let prev = prevTrue, DateCutoff.addDays(prev, delta: 1) == date {
                run += 1
            } else {
                run = 1
            }
            best = max(best, run)
            prevTrue = date
        }

        return StreakCounts(current: current, best: best)
    }

    public static func computeAllStreaks(
        evaluationsByDate: [String: DayEvaluation],
        today: String
    ) -> AllStreaks {
        let overall = computeOverallStreak(
            completionByDate: evaluationsByDate.mapValues(\.complete),
            today: today
        )
        let stretch = computeOverallStreak(
            completionByDate: evaluationsByDate.mapValues { $0.stretch.done },
            today: today
        )
        let meditate = computeOverallStreak(
            completionByDate: evaluationsByDate.mapValues { $0.meditate.done },
            today: today
        )
        let move = computeOverallStreak(
            completionByDate: evaluationsByDate.mapValues { $0.move.done },
            today: today
        )
        return AllStreaks(overall: overall, stretch: stretch, meditate: meditate, move: move)
    }
}
