import WidgetKit
import SwiftUI
import ActivityKit

struct DiskEntry: TimelineEntry {
    let date: Date
    let disk: DiskInfo?
}

struct DiskProvider: TimelineProvider {
    func placeholder(in context: Context) -> DiskEntry { DiskEntry(date: .now, disk: DiskInfo(total: 256_000_000_000, available: 64_000_000_000)) }
    func getSnapshot(in context: Context, completion: @escaping (DiskEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : DiskEntry(date: .now, disk: DiskInfo.read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<DiskEntry>) -> Void) {
        let entry = DiskEntry(date: .now, disk: DiskInfo.read())
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(15 * 60))))
    }
}

struct FreeSpaceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FreeSpace", provider: DiskProvider()) { entry in
            FreeSpaceEntryView(entry: entry)
        }
        .configurationDisplayName("Espacio libre")
        .description("Cuánto espacio libre te queda en el iPhone.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct FreeSpaceEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DiskEntry
    private var style: FreeSpaceView.Style {
        switch family {
        case .systemSmall: .small
        case .systemMedium: .medium
        case .systemLarge: .large
        case .accessoryCircular: .circular
        case .accessoryRectangular: .rectangular
        default: .inline
        }
    }
    var body: some View {
        FreeSpaceView(disk: entry.disk, style: style)
            .containerBackground(for: .widget) {
                switch family {
                case .accessoryCircular, .accessoryRectangular, .accessoryInline: Color.clear
                default: WidgetTone.background(entry.disk)
                }
            }
            .widgetURL(URL(string: "storageautopilot://clean"))
    }
}

struct ScanLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ScanActivityAttributes.self) { context in
            ScanLockScreenView(state: context.state)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: state.symbol).font(.title2).foregroundStyle(state.tint)
                        .symbolEffect(.pulse, isActive: state.stage == .scanning)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(Format.bytes(state.available)).font(.system(.title3, design: .rounded, weight: .bold)).monospacedDigit()
                        Text("libres").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.center) { Text(state.step).font(.headline).lineLimit(1) }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        Text(state.detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                        if state.stage == .scanning {
                            ScanProgressBar(fraction: state.fraction).tint(.blue)
                        } else if state.stage == .review {
                            Link(destination: URL(string: "storageautopilot://review")!) {
                                Text("Revisar").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                                    .background(.blue, in: Capsule())
                            }
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: state.symbol).foregroundStyle(state.tint)
            } compactTrailing: {
                if state.stage == .scanning {
                    if let fraction = state.fraction { ProgressView(value: min(max(fraction, 0), 1)).progressViewStyle(.circular).tint(.blue) }
                    else { ProgressView().progressViewStyle(.circular).tint(.blue) }
                } else { Text(Format.bytes(state.available).components(separatedBy: .whitespaces).first ?? "").monospacedDigit().font(.caption2.weight(.semibold)) }
            } minimal: {
                if state.stage == .scanning, let fraction = state.fraction {
                    ProgressView(value: min(max(fraction, 0), 1)).progressViewStyle(.circular).tint(.blue)
                } else {
                    Image(systemName: state.symbol).foregroundStyle(state.tint)
                }
            }
            .widgetURL(URL(string: "storageautopilot://clean"))
            .keylineTint(state.tint)
        }
    }
}

@main
struct StorageWidgetBundle: WidgetBundle {
    var body: some Widget {
        FreeSpaceWidget()
        ScanLiveActivity()
    }
}
