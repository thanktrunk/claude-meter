import SwiftUI
import WidgetKit

struct UsageEntry: TimelineEntry {
    let date: Date
    let limits: Limits?
}

struct WidgetRow: View {
    let name: String
    let window: LimitWindow
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            if window.isCurrent(now) {
                HStack {
                    ProgressView(value: Double(window.shownPercent), total: 100)
                    Text("\(window.shownPercent)% used").font(.system(size: 12)).monospacedDigit().fixedSize()
                }
                if let r = window.resetText {
                    Text(r).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.8)
                }
            } else {
                Text("Reset since last reading").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }
}

struct BarsContent: View {
    let entry: UsageEntry
    let small: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let l = entry.limits, let five = l.fiveHour {
                WidgetRow(name: "Current session", window: five, now: entry.date)
                if !small {
                    if let seven = l.sevenDay {
                        WidgetRow(name: "Current week (all models)", window: seven, now: entry.date)
                    }
                    LastReadView(date: l.capturedAt)
                }
            } else {
                NoDataView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct UsageWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: UsageEntry

    var body: some View {
        BarsContent(entry: entry, small: family == .systemSmall)
            .containerBackground(.background, for: .widget)
    }
}
