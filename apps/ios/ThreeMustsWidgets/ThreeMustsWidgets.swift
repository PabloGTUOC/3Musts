import SwiftUI
import ThreeMustsKit
import WidgetKit

struct PlaceholderEntry: TimelineEntry {
    let date: Date
    let blocks: [Block]
}

struct PlaceholderProvider: TimelineProvider {
    func placeholder(in context: Context) -> PlaceholderEntry {
        PlaceholderEntry(date: .now, blocks: Block.allCases)
    }

    func getSnapshot(in context: Context, completion: @escaping (PlaceholderEntry) -> Void) {
        completion(PlaceholderEntry(date: .now, blocks: Block.allCases))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PlaceholderEntry>) -> Void) {
        let entry = PlaceholderEntry(date: .now, blocks: Block.allCases)
        completion(Timeline(entries: [entry], policy: .never))
    }
}

struct ThreeMustsWidgetEntryView: View {
    var entry: PlaceholderProvider.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("3Musts")
                .font(.headline)
            Text("\(entry.blocks.count) blocks")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

@main
struct ThreeMustsPlaceholderWidget: Widget {
    let kind = "ThreeMustsPlaceholderWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PlaceholderProvider()) { entry in
            ThreeMustsWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("3Musts")
        .description("Daily Stretch, Meditate, and Move progress.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}
