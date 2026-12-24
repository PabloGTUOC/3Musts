import AppIntents
import SwiftData
import SwiftUI
import ThreeMustsKit
import WidgetKit

// MARK: - Timeline Provider

struct ThreeMustsWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetDaySnapshot
}

struct ThreeMustsTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> ThreeMustsWidgetEntry {
        ThreeMustsWidgetEntry(date: .now, snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (ThreeMustsWidgetEntry) -> Void) {
        if context.isPreview {
            completion(ThreeMustsWidgetEntry(date: .now, snapshot: .placeholder))
            return
        }
        completion(ThreeMustsWidgetEntry(date: .now, snapshot: loadSnapshot()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ThreeMustsWidgetEntry>) -> Void) {
        let now = Date()
        let entry = ThreeMustsWidgetEntry(date: now, snapshot: loadSnapshot(now: now))

        // Refresh at next local midnight so a new day resets cleanly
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

// MARK: - Reusable Widget Rings

private struct WidgetRing: View {
    let progress: Double
    let color: Color
    let lineWidth: CGFloat
    var trackOpacity: Double = 0.18

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(trackOpacity), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1.0, max(0.0, progress)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

private struct WidgetTripleRings: View {
    let snapshot: WidgetDaySnapshot
    var outerSize: CGFloat = 94
    var lineWidth: CGFloat = 8

    var body: some View {
        let middleSize = outerSize - (lineWidth * 2 + 6)
        let innerSize = middleSize - (lineWidth * 2 + 6)

        ZStack {
            WidgetRing(progress: snapshot.stretchProgress, color: Theme.Colors.stretch, lineWidth: lineWidth)
                .frame(width: outerSize, height: outerSize)

            WidgetRing(progress: snapshot.meditateProgress, color: Theme.Colors.meditate, lineWidth: lineWidth)
                .frame(width: middleSize, height: middleSize)

            WidgetRing(progress: snapshot.moveProgress, color: Theme.Colors.move, lineWidth: lineWidth)
                .frame(width: innerSize, height: innerSize)

            Text("\(snapshot.mustsDone) of 3")
                .font(.system(size: outerSize * 0.15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.primaryText)
        }
    }
}

// MARK: - Home & Lock Screen Widget Views

struct ThreeMustsWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ThreeMustsWidgetEntry
    private var language: String { AppGroupConfig.appLanguage }

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallView
            case .systemMedium:
                mediumView
            case .accessoryCircular:
                accessoryCircularView
            case .accessoryRectangular:
                accessoryRectangularView
            case .accessoryInline:
                accessoryInlineView
            default:
                smallView
            }
        }
        .environment(\.locale, L10n.locale(for: language))
    }

    // Home Screen Small: triple concentric ring + "x of 3"
    private var smallView: some View {
        VStack(spacing: 8) {
            WidgetTripleRings(snapshot: entry.snapshot, outerSize: 96, lineWidth: 8.5)

            HStack(spacing: 12) {
                mustLegendIcon(
                    symbol: Theme.Symbols.stretch,
                    must: .stretch,
                    done: entry.snapshot.stretchDone,
                    color: Theme.Colors.stretch
                )
                mustLegendIcon(
                    symbol: Theme.Symbols.meditate,
                    must: .meditate,
                    done: entry.snapshot.meditateDone,
                    color: Theme.Colors.meditate
                )
                mustLegendIcon(
                    symbol: Theme.Symbols.move,
                    must: .move,
                    done: entry.snapshot.moveDone,
                    color: Theme.Colors.move
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(for: .widget) {
            Theme.Colors.background
        }
    }

    private func mustLegendIcon(symbol: String, must: Must, done: Bool, color: Color) -> some View {
        HStack(spacing: 2) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(color)
            if done {
                Image(systemName: "checkmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(color)
            }
        }
        .opacity(done ? 1.0 : 0.9)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            done
                ? Text("\(must.displayName(language: language)), done")
                : Text("\(must.displayName(language: language)), remaining")
        )
    }

    // Home Screen Medium: 3 block rings + interactive "+10" button per block
    private var mediumView: some View {
        VStack(spacing: 6) {
            HStack {
                HStack(spacing: 5) {
                    Image(systemName: Theme.Symbols.move)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.Colors.move)
                    Text("Move")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.Colors.primaryText)
                }
                Spacer()
                Text("\(entry.snapshot.mustsDone) of 3 · \(entry.snapshot.repsLeftToday) left")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.Colors.secondaryText)
            }

            HStack(spacing: 10) {
                ForEach(Block.allCases, id: \.self) { block in
                    mediumBlockColumn(block: block)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(for: .widget) {
            Theme.Colors.background
        }
    }

    private func mediumBlockColumn(block: Block) -> some View {
        let tint = Theme.Colors.color(for: block)
        let textTint = Theme.Colors.textColor(for: block)
        let reps = entry.snapshot.reps(for: block)
        let target = entry.snapshot.blockTargetReps
        let progress = entry.snapshot.progress(for: block)

        return VStack(spacing: 5) {
            ZStack {
                WidgetRing(progress: progress, color: tint, lineWidth: 5)
                    .frame(width: 44, height: 44)

                Text("\(reps)")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(reps >= target ? textTint : Theme.Colors.primaryText)
            }

            Text(entry.snapshot.name(for: block))
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.Colors.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Button(intent: AddRepsIntent(block: BlockAppEnum(block: block), reps: 10)) {
                Text("+10")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(textTint)
                    .frame(maxWidth: .infinity)
                    .frame(height: 28)
                    .background(Capsule().fill(tint.opacity(0.18)))
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.Colors.surface)
        )
    }

    // Lock Screen Circular: reps gauge
    private var accessoryCircularView: some View {
        Gauge(value: entry.snapshot.overallRepsProgress) {
            Text("Reps")
        } currentValueLabel: {
            Text("\(entry.snapshot.repsLeftToday)")
                .font(.system(.body, design: .rounded, weight: .bold))
                .monospacedDigit()
        }
        .gaugeStyle(.accessoryCircular)
        .containerBackground(.clear, for: .widget)
    }

    // Lock Screen Rectangular: musts status + reps bars
    private var accessoryRectangularView: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(entry.snapshot.mustsDone) of 3 musts · \(entry.snapshot.repsLeftToday) left")
                .font(.system(.caption, design: .rounded, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)

            HStack(spacing: 4) {
                ForEach(Block.allCases, id: \.self) { block in
                    ProgressView(value: entry.snapshot.progress(for: block))
                        .progressViewStyle(.linear)
                }
            }

            HStack(spacing: 8) {
                Text("Stretch \(entry.snapshot.stretchDone ? "✓" : "○")")
                Text("Meditate \(entry.snapshot.meditateDone ? "✓" : "○")")
            }
            .font(.system(.caption2, design: .rounded, weight: .medium))
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(.clear, for: .widget)
    }

    // Lock Screen Inline
    private var accessoryInlineView: some View {
        Text("\(entry.snapshot.mustsDone)/3 · \(entry.snapshot.repsLeftToday) reps left")
            .font(.system(.body, design: .rounded))
            .monospacedDigit()
            .containerBackground(.clear, for: .widget)
    }
}

struct ThreeMustsHomeAndLockWidget: Widget {
    let kind = "ThreeMustsTodayWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ThreeMustsTimelineProvider()) { entry in
            ThreeMustsWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("3Musts Today")
        .description("Track your daily Stretch, Meditate, and Move rings and log +10 reps.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline
        ])
    }
}

// MARK: - iOS 18 Control Center Control

struct ControlBlockConfiguration: ControlConfigurationIntent {
    static let title: LocalizedStringResource = "Quick Log Block"

    @Parameter(title: "Block", default: .nextIncomplete)
    var block: ControlBlockSelection
}

struct QuickAddRepsControlWidget: ControlWidget {
    let kind = "ThreeMustsQuickAddControl"

    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(
            kind: kind,
            provider: QuickAddControlProvider()
        ) { value in
            ControlWidgetButton(action: ControlAddTenRepsIntent(target: value.selectedBlock)) {
                Label {
                    Text(value.subtitle)
                } icon: {
                    Image(systemName: Theme.Symbols.move)
                }
            }
            .tint(Theme.Colors.move)
        }
        .displayName("+10 Reps")
        .description("Log +10 reps in 3Musts from Control Center.")
    }
}

struct QuickAddControlValue {
    let selectedBlock: ControlBlockSelection
    let subtitle: String
}

struct QuickAddControlProvider: AppIntentControlValueProvider {
    func previewValue(configuration: ControlBlockConfiguration) -> QuickAddControlValue {
        let lang = AppGroupConfig.appLanguage
        return QuickAddControlValue(
            selectedBlock: configuration.block,
            subtitle: L10n.format("+10 %@", language: lang, label(for: configuration.block, language: lang))
        )
    }

    func currentValue(configuration: ControlBlockConfiguration) async throws -> QuickAddControlValue {
        let lang = AppGroupConfig.appLanguage
        let block = configuration.block
        if let fixed = block.fixedBlock {
            return QuickAddControlValue(
                selectedBlock: block,
                subtitle: L10n.format("+10 %@", language: lang, fixed.displayName(language: lang))
            )
        }
        let isSignedIn = KeychainSessionStore().load() != nil
        if let container = try? PersistenceContainer.makeContainer() {
            let snap = WidgetSnapshotLoader.load(modelContainer: container, isSignedIn: isSignedIn)
            if let next = snap.firstIncompleteBlock {
                return QuickAddControlValue(
                    selectedBlock: block,
                    subtitle: L10n.format("+10 %@", language: lang, next.displayName(language: lang))
                )
            }
        }
        return QuickAddControlValue(selectedBlock: block, subtitle: L10n.string("+10 Reps", language: lang))
    }

    private func label(for selection: ControlBlockSelection, language: String) -> String {
        switch selection {
        case .nextIncomplete: return L10n.string("Next", language: language)
        case .legs: return Block.legs.displayName(language: language)
        case .core: return Block.core.displayName(language: language)
        case .upper: return Block.upper.displayName(language: language)
        }
    }
}

// MARK: - Widget Bundle Entry Point

@main
struct ThreeMustsWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ThreeMustsHomeAndLockWidget()
        QuickAddRepsControlWidget()
    }
}
