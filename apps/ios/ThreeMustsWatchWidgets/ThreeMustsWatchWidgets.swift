import SwiftUI
import ThreeMustsKit
import WidgetKit

struct WatchPlaceholderEntry: TimelineEntry {
    let date: Date
    let mustsCount: Int
}

struct WatchPlaceholderProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchPlaceholderEntry {
        WatchPlaceholderEntry(date: .now, mustsCount: Must.allCases.count)
    }

    func getSnapshot(in context: Context, completion: @escaping (WatchPlaceholderEntry) -> Void) {
        completion(WatchPlaceholderEntry(date: .now, mustsCount: Must.allCases.count))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchPlaceholderEntry>) -> Void) {
        let entry = WatchPlaceholderEntry(date: .now, mustsCount: Must.allCases.count)
        completion(Timeline(entries: [entry], policy: .never))
    }
}

struct ThreeMustsWatchWidgetEntryView: View {
    var entry: WatchPlaceholderProvider.Entry

    var body: some View {
        VStack(spacing: 2) {
            Text("3Musts")
                .font(.caption2.bold())
            Text("\(entry.mustsCount)")
                .font(.headline)
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

@main
struct ThreeMustsWatchPlaceholderWidget: Widget {
    let kind = "ThreeMustsWatchPlaceholderWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WatchPlaceholderProvider()) { entry in
            ThreeMustsWatchWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("3Musts")
        .description("Reps remaining today.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
