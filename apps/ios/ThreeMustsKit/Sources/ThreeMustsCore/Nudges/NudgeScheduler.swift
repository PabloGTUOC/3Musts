import Foundation

public enum NudgeCategory {
    public static let reps = "REPS"
    public static let add10Action = "ADD_10_REPS"
    public static let evening = "EVENING_REMINDER"
}

public struct RemainingRepsByBlock: Equatable, Sendable {
    public var legs: Int
    public var core: Int
    public var upper: Int

    public init(legs: Int, core: Int, upper: Int) {
        self.legs = max(0, legs)
        self.core = max(0, core)
        self.upper = max(0, upper)
    }

    public var totalRemaining: Int {
        legs + core + upper
    }

    public var isDone: Bool {
        totalRemaining == 0
    }
}

public struct ScheduledNudge: Equatable, Sendable {
    public var identifier: String
    public var categoryIdentifier: String
    public var title: String
    public var body: String
    public var fireDate: Date

    public init(
        identifier: String,
        categoryIdentifier: String,
        title: String,
        body: String,
        fireDate: Date
    ) {
        self.identifier = identifier
        self.categoryIdentifier = categoryIdentifier
        self.title = title
        self.body = body
        self.fireDate = fireDate
    }
}

/// Pure notification schedule builder (testable across weekdays, completion states, and DST days).
public enum NudgeScheduler {
    public static func buildSchedule(
        settings: UserSettingsValue,
        now: Date,
        timeZone: TimeZone,
        remainingReps: RemainingRepsByBlock,
        missingMusts: [Must],
        isDayComplete: Bool,
        horizonDays: Int = 1,
        defaultBlockTarget: Int = 100,
        language: String? = nil
    ) -> [ScheduledNudge] {
        guard horizonDays >= 1 else { return [] }
        let lang = language ?? settings.language

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone

        let startParts = parseTime(settings.workStart) ?? (9, 0)
        let endParts = parseTime(settings.workEnd) ?? (18, 0)
        let intervalMinutes = max(15, settings.nudgeInterval)
        let workDaysSet = Set(settings.workDays)

        var nudges: [ScheduledNudge] = []

        for dayOffset in 0..<horizonDays {
            guard let dayDate = cal.date(byAdding: .day, value: dayOffset, to: now) else { continue }
            let dayComps = cal.dateComponents([.year, .month, .day, .weekday], from: dayDate)
            guard let year = dayComps.year,
                  let month = dayComps.month,
                  let day = dayComps.day,
                  let swiftWeekday = dayComps.weekday else { continue }

            // Convert Swift weekday (1=Sun..7=Sat) to ISO weekday (1=Mon..7=Sun)
            let isoWeekday = ((swiftWeekday + 5) % 7) + 1
            let dateKey = String(format: "%04d-%02d-%02d", year, month, day)

            let dayRemaining: RemainingRepsByBlock
            let dayMissingMusts: [Must]
            let dayComplete: Bool

            if dayOffset == 0 {
                dayRemaining = remainingReps
                dayMissingMusts = missingMusts
                dayComplete = isDayComplete
            } else {
                dayRemaining = RemainingRepsByBlock(
                    legs: defaultBlockTarget,
                    core: defaultBlockTarget,
                    upper: defaultBlockTarget
                )
                dayMissingMusts = Must.allCases
                dayComplete = false
            }

            // 1. Workday rep nudges (only on configured work days and while reps remain)
            if workDaysSet.contains(isoWeekday), !dayRemaining.isDone {
                if let windowStart = makeWallClockDate(calendar: cal, year: year, month: month, day: day, hour: startParts.0, minute: startParts.1),
                   let windowEnd = makeWallClockDate(calendar: cal, year: year, month: month, day: day, hour: endParts.0, minute: endParts.1),
                   windowStart < windowEnd {
                    let body = repNudgeBody(remaining: dayRemaining, language: lang)
                    let title = L10n.string("Time to move", language: lang)
                    var slotIndex = 0
                    var cursor = windowStart
                    while cursor <= windowEnd {
                        if cursor > now {
                            nudges.append(ScheduledNudge(
                                identifier: "nudge.reps.\(dateKey).\(slotIndex)",
                                categoryIdentifier: NudgeCategory.reps,
                                title: title,
                                body: body,
                                fireDate: cursor
                            ))
                        }
                        slotIndex += 1
                        cursor = cursor.addingTimeInterval(TimeInterval(intervalMinutes * 60))
                    }
                }
            }

            // 2. Evening reminder at 20:30 local wall-clock time (only if day is still incomplete)
            if !dayComplete,
               let eveningDate = makeWallClockDate(calendar: cal, year: year, month: month, day: day, hour: 20, minute: 30),
               eveningDate > now {
                nudges.append(ScheduledNudge(
                    identifier: "nudge.evening.\(dateKey)",
                    categoryIdentifier: NudgeCategory.evening,
                    title: L10n.string("Daily check-in", language: lang),
                    body: eveningReminderBody(missingMusts: dayMissingMusts, remaining: dayRemaining, language: lang),
                    fireDate: eveningDate
                ))
            }
        }

        // Stay well within iOS's 64 pending local notification limit
        if nudges.count > 60 {
            return Array(nudges.prefix(60))
        }
        return nudges
    }

    public static func repNudgeBody(
        remaining: RemainingRepsByBlock,
        language: String = "en"
    ) -> String {
        var parts: [String] = []
        if remaining.legs > 0 {
            parts.append(L10n.format("%@ %lld left", language: language, Block.legs.displayName(language: language), remaining.legs))
        }
        if remaining.core > 0 {
            parts.append(L10n.format("%@ %lld left", language: language, Block.core.displayName(language: language), remaining.core))
        }
        if remaining.upper > 0 {
            parts.append(L10n.format("%@ %lld left", language: language, Block.upper.displayName(language: language), remaining.upper))
        }
        return parts.joined(separator: " · ")
    }

    public static func eveningReminderBody(
        missingMusts: [Must],
        remaining: RemainingRepsByBlock,
        language: String = "en"
    ) -> String {
        let names: [String] = missingMusts.map { must in
            switch must {
            case .stretch:
                return Must.stretch.displayName(language: language)
            case .meditate:
                return Must.meditate.displayName(language: language)
            case .move:
                if remaining.totalRemaining > 0 {
                    return L10n.format("Move (%lld reps left)", language: language, remaining.totalRemaining)
                }
                return Must.move.displayName(language: language)
            }
        }
        if names.isEmpty {
            return L10n.string("Finish your 3Musts before midnight.", language: language)
        }
        return L10n.format("Still left today: %@.", language: language, names.joined(separator: ", "))
    }

    private static func parseTime(_ hhmm: String) -> (Int, Int)? {
        let parts = hhmm.split(separator: ":")
        guard parts.count == 2,
              let h = Int(parts[0]), (0...23).contains(h),
              let m = Int(parts[1]), (0...59).contains(m) else {
            return nil
        }
        return (h, m)
    }

    private static func makeWallClockDate(
        calendar: Calendar,
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int
    ) -> Date? {
        var comps = DateComponents()
        comps.calendar = calendar
        comps.timeZone = calendar.timeZone
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        return calendar.date(from: comps)
    }
}
