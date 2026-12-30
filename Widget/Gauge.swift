import SwiftUI
import WidgetKit

struct NoDataView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Claude usage").font(.system(size: 12, weight: .semibold))
            Text("No data yet. Open Claude Usage.").font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}

struct LastReadView: View {
    let date: Date

    var body: some View {
        Text("Last read \(date.formatted(date: .abbreviated, time: .shortened))")
            .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
    }
}

/// A 270-degree arc, open at the bottom and filled by the used share.
struct UsageArc: View {
    let percent: Int

    private var color: Color { percent >= 90 ? .red : percent >= 75 ? .orange : .accentColor }

    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height), line = side * 0.1
            ZStack {
                arc(1, line).foregroundStyle(.primary.opacity(0.15))
                if percent > 0 { arc(Double(percent) / 100, line).foregroundStyle(color).widgetAccentable() }
                VStack(spacing: -1) {
                    Text("\(percent)%").font(.system(size: side * (percent >= 100 ? 0.22 : 0.26), weight: .semibold, design: .rounded)).monospacedDigit()
                    Text("used").font(.system(size: max(side * 0.12, 9))).foregroundStyle(.secondary)
                }
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func arc(_ share: Double, _ line: CGFloat) -> some View {
        Circle().trim(from: 0, to: 0.75 * share)
            .stroke(style: StrokeStyle(lineWidth: line, lineCap: .round))
            .rotationEffect(.degrees(135))
            .padding(line / 2)
    }
}

struct GaugeColumn: View {
    let name: String
    let window: LimitWindow
    let now: Date

    var body: some View {
        VStack(spacing: 4) {
            Text(name).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
            if window.isCurrent(now) {
                UsageArc(percent: window.shownPercent)
                Text(window.shortResetText ?? " ").font(.system(size: 10)).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.75)
            } else {
                Text("Reset since last reading").font(.system(size: 11)).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).frame(maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(window.isCurrent(now)
            ? "\(name), \(window.shownPercent) percent used. \(window.shortResetText ?? "")"
            : "\(name), reset since last reading")
    }
}

struct GaugeContent: View {
    let entry: UsageEntry
    let small: Bool

    var body: some View {
        if let l = entry.limits, let five = l.fiveHour {
            if small {
                GaugeColumn(name: "Current session", window: five, now: entry.date)
            } else {
                VStack(spacing: 4) {
                    HStack(spacing: 12) {
                        GaugeColumn(name: "Current session", window: five, now: entry.date)
                        if let seven = l.sevenDay {
                            GaugeColumn(name: "Current week (all models)", window: seven, now: entry.date)
                        }
                    }
                    LastReadView(date: l.capturedAt)
                }
            }
        } else {
            NoDataView().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

struct GaugeWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: UsageEntry

    var body: some View {
        GaugeContent(entry: entry, small: family == .systemSmall)
            .containerBackground(.background, for: .widget)
    }
}
