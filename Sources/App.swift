#if canImport(SwiftUI)
import AppKit
import SwiftUI
import WidgetKit

final class UsageModel: ObservableObject {
    @Published var usage = UsageSummary()
    @Published var limits: Limits?
    @Published var updated: Date?
    @Published var limitsProblem: String?
    @Published var readingLimits = false
    private let reader = LogReader()
    private let queue = DispatchQueue(label: "claude-usage-reader", qos: .utility)
    private let planReader = PlanUsageReader()
    private let planQueue = DispatchQueue(label: "claude-usage-limits", qos: .utility)
    private var failures = 0
    private var nextLimits = Date.distantPast
    private var timer: Timer?
    private var snapshot: Snapshot?

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
    }

    /// Fixed numbers for the pictures in the README. Reads and starts nothing.
    init(sample usage: UsageSummary, limits: Limits) {
        self.usage = usage
        self.limits = limits
        updated = limits.capturedAt
    }

    /// Hands the current numbers to the desktop widget, and redraws it when the limits changed.
    private func updateWidget() {
        let new = Snapshot(limits: limits, today: usage.today, week: usage.week)
        guard updated != nil, new != snapshot else { return }
        do { try new.save(home: FileManager.default.homeDirectoryForCurrentUser) } catch { return }
        if snapshot == nil || new.limits != snapshot?.limits { WidgetCenter.shared.reloadAllTimelines() }
        snapshot = new
    }

    /// Called on the main thread, so `readingLimits` is enough to keep two readings from overlapping.
    private func refreshLimits(now: Bool) {
        guard !readingLimits, now || Date() >= nextLimits else { return }
        readingLimits = true
        let started = Date()
        planQueue.async { [weak self] in
            guard let self = self else { return }
            let result = self.planReader.read()
            if case .success(let l) = result { LimitStore.save(l) }
            DispatchQueue.main.async {
                switch result {
                case .success(let l):
                    self.limits = l
                    self.limitsProblem = nil
                    self.failures = 0
                    self.updateWidget()
                case .failure(let e):
                    self.limitsProblem = e.message
                    self.failures += 1
                }
                // A little early, so that the once-a-minute timer does not just miss it.
                self.nextLimits = started.addingTimeInterval(Double(RetryWait.minutes(self.failures)) * 60 - 5)
                self.readingLimits = false
            }
        }
    }

    func refresh(limitsNow: Bool = false) {
        refreshLimits(now: limitsNow)
        queue.async { [weak self] in
            guard let self = self else { return }
            let usage = self.reader.summary()
            let limits = LimitStore.load()
            DispatchQueue.main.async {
                self.usage = usage
                self.limits = limits
                self.updated = Date()
                self.updateWidget()
            }
        }
    }

    var title: String {
        if let w = limits?.fiveHour, w.isCurrent(Date()) { return "\(w.shownPercent)%" }
        return short(usage.today.main)
    }
}

struct LimitRow: View {
    let name: String
    let window: LimitWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).bold()
            if window.isCurrent(Date()) {
                HStack {
                    ProgressView(value: Double(window.shownPercent), total: 100)
                    Text("\(window.shownPercent)% used").monospacedDigit().fixedSize()
                }
                if let r = window.resetText {
                    Text(r).font(.caption).foregroundColor(.secondary)
                }
            } else {
                Text("Reset since last reading").foregroundColor(.secondary)
            }
        }
    }
}

struct WeekBars: View {
    let days: [DayUsage]

    var body: some View {
        let top = max(days.map { $0.tokens.main }.max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(days) { d in
                VStack(spacing: 3) {
                    Text(d.tokens.main == 0 ? " " : short(d.tokens.main))
                        .font(.system(size: 9)).foregroundColor(.secondary).lineLimit(1).fixedSize()
                    RoundedRectangle(cornerRadius: 2).fill(Color.accentColor)
                        .frame(height: max(2, 50 * CGFloat(d.tokens.main) / CGFloat(top)))
                    Text(d.day.formatted(.dateTime.weekday(.abbreviated)))
                        .font(.system(size: 9)).foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 82, alignment: .bottom)
    }
}

struct Panel: View {
    @ObservedObject var model: UsageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Claude usage").font(.headline)

            if let l = model.limits {
                if let w = l.fiveHour { LimitRow(name: "Current session", window: w) }
                if let w = l.sevenDay { LimitRow(name: "Current week (all models)", window: w) }
                Text("Last read \(l.capturedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundColor(.secondary)
            } else if model.limitsProblem == nil {
                Text("Reading plan limits…").font(.caption).foregroundColor(.secondary)
            }
            if let problem = model.limitsProblem {
                Text("Limits could not be refreshed. \(problem)")
                    .font(.caption).foregroundColor(.orange).fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            if model.usage.logsFound {
                Text("Claude Code tokens on this Mac").font(.subheadline)
                row("Today", model.usage.today, model.usage.todayCost)
                row("Last 7 days", model.usage.week, model.usage.weekCost)
                WeekBars(days: model.usage.days)
                ForEach(model.usage.models.prefix(4)) { m in
                    HStack {
                        Text(m.model).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text("\(short(m.tokens.main)) · \(m.cost.text)").monospacedDigit()
                    }
                    .font(.caption)
                }
                Text("Estimate at Claude API list prices. Not your bill; plans have a fixed price."
                     + (model.usage.weekCost.incomplete ? " Models without a known price are left out." : ""))
                    .font(.system(size: 10)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(model.updated == nil ? "Reading usage…" : "No Claude Code logs found on this Mac.")
                    .foregroundColor(.secondary)
            }

            Divider()
            HStack {
                Button("Refresh") { model.refresh(limitsNow: true) }
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 320)
    }

    private func row(_ name: String, _ t: Tokens, _ cost: Cost) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack {
                Text(name)
                Spacer()
                Text("\(short(t.main)) · \(cost.text)").bold().monospacedDigit()
            }
            Text("in \(short(t.input)) · out \(short(t.output)) · cache write \(short(t.cacheWrite)) · cache read \(short(t.cacheRead))")
                .font(.system(size: 10)).foregroundColor(.secondary)
        }
    }
}

struct ClaudeUsageApp: App {
    @StateObject private var model = UsageModel()

    var body: some Scene {
        MenuBarExtra {
            Panel(model: model)
        } label: {
            Image(systemName: "gauge")
            Text(model.title)
        }
        .menuBarExtraStyle(.window)
    }
}
#endif
