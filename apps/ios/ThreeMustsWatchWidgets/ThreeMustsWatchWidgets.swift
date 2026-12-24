import SwiftData
import SwiftUI
import ThreeMustsKit
import WidgetKit

struct WatchComplicationEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetDaySnapshot
}

struct WatchComplicationProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchComplicationEntry {
        WatchComplicationEntry(date: .now, snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (WatchComplicationEntry) -> Void) {
        if context.isPreview {
            completion(WatchComplicationEntry(date: .now, snapshot: .placeholder))
            return
        }
        completion(WatchComplicationEntry(date: .now, snapshot: loadSnapshot()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchComplicationEntry>) -> Void) {
        let now = Date()
        let entry = WatchComplicationEntry(date: now, snapshot: loadSnapshot(now: now))
        let cal = Calendar.current
        let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))
            ?? now.addingTimeInterval(3600 * 6)
        completion(Timeline(entries: [entry], policy: .after(tomorrow)))
    }

    private func loadSnapshot(now: Date = Date()) -> WidgetDaySnapshot {
        let isSignedIn = KeychainSessionStore().load() != nil
        guard let container = try? PersistenceContainer.makeContainer() else {
            return .placeholder
        }
        return WidgetSnapshotLoader.load(
            modelContainer: container,
            now: now,
            timeZone: .current,
            isSignedIn: isSignedIn
        )
    }
}

struct ThreeMustsWatchWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WatchComplicationEntry
    private var language: String { AppGroupConfig.appLanguage }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                circularView
            case .accessoryRectangular:
                rectangularView
            case .accessoryInline:
                inlineView
            default:
                circularView
            }
        }
        .environment(\.locale, L10n.locale(for: language))
    }

    private var circularView: some View {
        Gauge(value: entry.snapshot.overallRepsProgress) {
            Text("Left")
        } currentValueLabel: {
            Text("\(entry.snapshot.repsLeftToday)")
                .font(.system(.body, design: .rounded, weight: .bold))
                .monospacedDigit()
        }
        .gaugeStyle(.accessoryCircular)
        .tint(Theme.Colors.move)
        .containerBackground(.clear, for: .widget)
    }

    private var rectangularView: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("\(entry.snapshot.repsLeftToday) reps left")
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .monospacedDigit()
                Spacer()
                Text("\(entry.snapshot.mustsDone)/3")
                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                    .monospacedDigit()
            }

            HStack(spacing: 4) {
                ProgressView(value: entry.snapshot.progress(for: .legs))
                    .tint(Theme.Colors.legs)
                ProgressView(value: entry.snapshot.progress(for: .core))
                    .tint(Theme.Colors.core)
                ProgressView(value: entry.snapshot.progress(for: .upper))
                    .tint(Theme.Colors.upper)
            }
            .progressViewStyle(.linear)

            Text("Stretch \(entry.snapshot.stretchDone ? "✓" : "○") Meditate \(entry.snapshot.meditateDone ? "✓" : "○")")
                .font(.system(.caption2, design: .rounded, weight: .medium))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(.clear, for: .widget)
    }

    private var inlineView: some View {
        Text("\(entry.snapshot.repsLeftToday) reps left")
            .font(.system(.body, design: .rounded))
            .monospacedDigit()
            .containerBackground(.clear, for: .widget)
    }
}

@main
struct ThreeMustsWatchWidget: Widget {
    let kind = "ThreeMustsWatchComplication"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WatchComplicationProvider()) { entry in
            ThreeMustsWatchWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("3Musts Reps Left")
        .description("Reps remaining today and daily musts status.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
