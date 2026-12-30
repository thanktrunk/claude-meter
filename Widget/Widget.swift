import SwiftUI
import WidgetKit

/// Only reads the small snapshot that the menu bar app writes. No network, and it never runs Claude Code.
struct UsageProvider: TimelineProvider {
    /// In the sandbox the usual home folder is the widget's own container, so ask for the real one.
    static var home: URL? {
        getpwuid(getuid()).map { URL(fileURLWithPath: String(cString: $0.pointee.pw_dir)) }
    }

    func placeholder(in context: Context) -> UsageEntry { UsageEntry(date: Date(), limits: nil) }

    func getSnapshot(in context: Context, completion: @escaping (UsageEntry) -> Void) {
        completion(UsageEntry(date: Date(), limits: Self.home.flatMap(Snapshot.load)?.limits))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UsageEntry>) -> Void) {
        let now = Date(), limits = Self.home.flatMap(Snapshot.load)?.limits
        // One more entry at each reset, so that an old percentage does not stay after it.
        let resets = [limits?.fiveHour?.resetsAt, limits?.sevenDay?.resetsAt].compactMap { $0 }.filter { $0 > now }
        let entries = ([now] + Set(resets).sorted()).map { UsageEntry(date: $0, limits: limits) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }
}

struct ClaudeUsageWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "local.claude-usage-widget.limits", provider: UsageProvider()) {
            UsageWidgetView(entry: $0)
        }
        .configurationDisplayName("Claude Usage")
        .description("Your Claude Code session and week limits.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct ClaudeUsageGaugeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "local.claude-usage-widget.gauge", provider: UsageProvider()) {
            GaugeWidgetView(entry: $0)
        }
        .configurationDisplayName("Claude Usage Gauge")
        .description("Your Claude Code session and week limits as gauges.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct ClaudeUsageWidgets: WidgetBundle {
    var body: some Widget {
        ClaudeUsageWidget()
        ClaudeUsageGaugeWidget()
    }
}
