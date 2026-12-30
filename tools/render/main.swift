import AppKit
import SwiftUI

// Draws the README pictures from the app's own views with made-up numbers.
// It never reads the Claude Code logs or the limits file. Run with: bash tools/render.sh

let now = Date()
var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = .current
let today = calendar.startOfDay(for: now)
let hour = calendar.dateInterval(of: .hour, for: now)!.end

// One typical response per model, and how many of them on each of the last 7 days.
let sample: [(model: String, response: Tokens, perDay: [Int])] = [
    ("claude-opus-5-6", Tokens(input: 10, output: 900, cacheWrite: 4_000, cacheRead: 90_000), [40, 65, 12, 20, 80, 55, 30]),
    ("claude-sonnet-5-6", Tokens(input: 8, output: 700, cacheWrite: 3_000, cacheRead: 60_000), [30, 20, 0, 15, 45, 50, 25]),
    ("claude-haiku-5-5", Tokens(input: 15, output: 400, cacheWrite: 2_000, cacheRead: 30_000), [10, 25, 15, 0, 20, 15, 12]),
]

func sampleUsage() -> UsageSummary {
    var s = UsageSummary()
    s.logsFound = true
    s.days = (0..<7).map { DayUsage(day: calendar.date(byAdding: .day, value: $0 - 6, to: today)!) }
    for (model, response, perDay) in sample {
        let price = Prices.cost(model: model, tokens: response, usage: [:])
        var tokens = Tokens(), cost = Cost()
        for (day, count) in perDay.enumerated() {
            for _ in 0..<count {
                s.days[day].tokens = s.days[day].tokens + response
                tokens = tokens + response
                cost = cost + price
                if day == 6 { s.today = s.today + response; s.todayCost = s.todayCost + price }
            }
        }
        s.week = s.week + tokens
        s.weekCost = s.weekCost + cost
        s.models.append(ModelUsage(model: model, tokens: tokens, cost: cost))
    }
    return s
}

let limits = Limits(
    fiveHour: LimitWindow(usedPercent: 42, resetsAt: hour.addingTimeInterval(2 * 3600)),
    sevenDay: LimitWindow(usedPercent: 78, resetsAt: calendar.date(byAdding: .hour, value: 3 * 24 + 9, to: today)!),
    capturedAt: now)

@MainActor func plate(_ radius: CGFloat) -> some View {
    RoundedRectangle(cornerRadius: radius).fill(Color(nsColor: .windowBackgroundColor))
        .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
}

/// The system's progress bar turns gray in a window that is not shown, so draw it as it looks in the open app.
struct ActiveBar: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        GeometryReader { g in
            Capsule().fill(.primary.opacity(0.1))
            Capsule().fill(Color.accentColor).frame(width: g.size.width * (configuration.fractionCompleted ?? 0))
        }
        .frame(height: 8)
    }
}

struct Card<Content: View>: View {
    let width: CGFloat
    @ViewBuilder let content: Content
    var body: some View {
        content.padding(16).frame(width: width, height: 164)
            .background { plate(22) }
    }
}

@MainActor func draw(_ name: String, dark: Bool, _ view: some View) throws {
    let backdrop = dark ? Color(red: 0.17, green: 0.20, blue: 0.27) : Color(red: 0.80, green: 0.85, blue: 0.92)
    let host = NSHostingView(rootView: view.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(backdrop.ignoresSafeArea()).environment(\.colorScheme, dark ? .dark : .light).progressViewStyle(ActiveBar()))
    host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    host.frame = NSRect(origin: .zero, size: host.fittingSize)
    // Never shown on screen; some controls only draw inside a window.
    let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.appearance = host.appearance
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    host.wantsLayer = true
    let size = host.bounds.size
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    image.size = size
    host.cacheDisplay(in: host.bounds, to: image)
    let file = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("\(name)-\(dark ? "dark" : "light").png")
    try image.representation(using: .png, properties: [:])!.write(to: file)
    print(file.lastPathComponent)
}

@MainActor func drawAll() throws {
    let entry = UsageEntry(date: now, limits: limits)
    for dark in [false, true] {
        try draw("panel", dark: dark, Panel(model: UsageModel(sample: sampleUsage(), limits: limits))
            .background { plate(12) })
        try draw("bars", dark: dark, HStack(spacing: 20) {
            Card(width: 164) { BarsContent(entry: entry, small: true) }
            Card(width: 344) { BarsContent(entry: entry, small: false) }
        })
        try draw("gauge", dark: dark, HStack(spacing: 20) {
            Card(width: 164) { GaugeContent(entry: entry, small: true) }
            Card(width: 344) { GaugeContent(entry: entry, small: false) }
        })
    }
}

NSApplication.shared.setActivationPolicy(.prohibited)
try MainActor.assumeIsolated { try drawAll() }
