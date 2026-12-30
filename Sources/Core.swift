import Foundation

struct Tokens: Codable, Equatable {
    var input = 0, output = 0, cacheWrite = 0, cacheRead = 0
    /// Headline number. Cache reads are shown separately because they dwarf everything else.
    var main: Int { input + output + cacheWrite }
    static func + (a: Tokens, b: Tokens) -> Tokens {
        Tokens(input: a.input + b.input, output: a.output + b.output,
               cacheWrite: a.cacheWrite + b.cacheWrite, cacheRead: a.cacheRead + b.cacheRead)
    }
}

struct Entry {
    let key: String
    let date: Date
    let model: String
    let tokens: Tokens
    let cost: Cost
}

struct DayUsage: Identifiable {
    let day: Date
    var tokens = Tokens()
    var id: Date { day }
}

struct ModelUsage: Identifiable {
    let model: String
    let tokens: Tokens
    let cost: Cost
    var id: String { model }
}

struct UsageSummary {
    var logsFound = false
    var today = Tokens()
    var week = Tokens()
    var todayCost = Cost()
    var weekCost = Cost()
    var days: [DayUsage] = []       // oldest first, always 7
    var models: [ModelUsage] = []   // last 7 days, largest first
}

/// Reads the session logs that Claude Code writes on this Mac. Read-only.
final class LogReader {
    private struct Cached { let size: Int; let modified: Date; let parsed: Int; let entries: [Entry] }
    private var cache: [String: Cached] = [:]
    private let roots: [URL]
    private let iso = ISO8601DateFormatter()
    private let isoPlain = ISO8601DateFormatter()

    init(roots: [URL] = LogReader.defaultRoots()) {
        self.roots = roots
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    static func defaultRoots() -> [URL] {
        if let dir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !dir.isEmpty {
            return [URL(fileURLWithPath: dir).appendingPathComponent("projects")]
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appendingPathComponent(".claude/projects"),
                home.appendingPathComponent(".config/claude/projects")]
    }

    func summary(now: Date = Date(), calendar: Calendar = .current) -> UsageSummary {
        let startToday = calendar.startOfDay(for: now)
        let startWeek = calendar.date(byAdding: .day, value: -6, to: startToday)!
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: startToday)!
        var result = UsageSummary()
        var unique: [String: Entry] = [:]
        var seen = Set<String>()

        for root in roots {
            guard let files = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]) else { continue }
            for case let url as URL in files where url.pathExtension == "jsonl" {
                result.logsFound = true
                guard let v = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
                      let modified = v.contentModificationDate, modified >= startWeek else { continue }
                let path = url.path, size = v.fileSize ?? 0
                seen.insert(path)
                if cache[path]?.size != size || cache[path]?.modified != modified {
                    // Logs only grow, so read just the new part when a file got longer.
                    let old = cache[path].flatMap { size > $0.size ? $0 : nil }
                    let new = parse(url, from: old?.parsed ?? 0)
                    cache[path] = Cached(size: size, modified: modified, parsed: new.end,
                                         entries: (old?.entries ?? []) + new.entries)
                }
                // One response is logged on several lines, and resumed sessions copy old lines
                // into new files. Count each response once, keeping its most complete record.
                for e in cache[path]!.entries where e.date >= startWeek && e.date < tomorrow {
                    if let old = unique[e.key], old.tokens.output >= e.tokens.output { continue }
                    unique[e.key] = e
                }
            }
        }
        cache = cache.filter { seen.contains($0.key) }

        var byDay: [Date: Tokens] = [:], byModel: [String: Tokens] = [:], modelCost: [String: Cost] = [:]
        for e in unique.values {
            let day = calendar.startOfDay(for: e.date)
            byDay[day] = (byDay[day] ?? Tokens()) + e.tokens
            byModel[e.model] = (byModel[e.model] ?? Tokens()) + e.tokens
            modelCost[e.model] = (modelCost[e.model] ?? Cost()) + e.cost
            result.week = result.week + e.tokens
            result.weekCost = result.weekCost + e.cost
            if day == startToday { result.todayCost = result.todayCost + e.cost }
        }
        result.today = byDay[startToday] ?? Tokens()
        result.days = (0..<7).map {
            let d = calendar.date(byAdding: .day, value: $0, to: startWeek)!
            return DayUsage(day: d, tokens: byDay[d] ?? Tokens())
        }
        result.models = byModel.map { ModelUsage(model: $0.key, tokens: $0.value, cost: modelCost[$0.key] ?? Cost()) }
            .sorted { ($0.tokens.main, $1.model) > ($1.tokens.main, $0.model) }
        return result
    }

    /// Parses complete lines from byte `from` on. `end` is where the next read should start.
    /// Reads in 1 MB pieces, so memory use does not depend on the size of the logs.
    private func parse(_ url: URL, from: Int) -> (entries: [Entry], end: Int) {
        guard let file = try? FileHandle(forReadingFrom: url) else { return ([], from) }
        defer { try? file.close() }
        guard (try? file.seek(toOffset: UInt64(from))) != nil else { return ([], from) }
        var entries: [Entry] = [], end = from, rest = Data(), more = true
        while more {
            pooled {
                guard let chunk = try? file.read(upToCount: 1 << 20), !chunk.isEmpty else { more = false; return }
                guard let last = chunk.lastIndex(of: 10) else { rest.append(chunk); return }
                rest.append(chunk[...last])
                for line in rest.split(separator: 10) {
                    if let e = entry(line) { entries.append(e) }
                }
                end += rest.count
                rest = Data(chunk[(last + 1)...])
            }
        }
        return (entries, end)
    }

    private static let marker = Data("\"usage\"".utf8)

    private func entry(_ line: Data) -> Entry? {
        guard line.range(of: Self.marker) != nil else { return nil }
        return pooled {
            guard let o = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  o["type"] as? String == "assistant",
                  let m = o["message"] as? [String: Any],
                  let u = m["usage"] as? [String: Any],
                  let stamp = o["timestamp"] as? String,
                  let date = iso.date(from: stamp) ?? isoPlain.date(from: stamp) else { return nil }
            let model = m["model"] as? String ?? "unknown"
            if model == "<synthetic>" { return nil }
            func n(_ k: String) -> Int { (u[k] as? NSNumber)?.intValue ?? 0 }
            let id = m["id"] as? String ?? o["uuid"] as? String ?? UUID().uuidString
            let tokens = Tokens(input: n("input_tokens"), output: n("output_tokens"),
                                cacheWrite: n("cache_creation_input_tokens"), cacheRead: n("cache_read_input_tokens"))
            return Entry(key: id, date: date, model: model, tokens: tokens,
                         cost: Prices.cost(model: model, tokens: tokens, usage: u))
        }
    }
}

/// Frees Foundation's temporary objects right away on the Mac.
private func pooled<T>(_ work: () -> T) -> T {
    #if canImport(ObjectiveC)
    return autoreleasepool(invoking: work)
    #else
    return work()
    #endif
}

// MARK: Plan limits

struct LimitWindow: Codable, Equatable {
    let usedPercent: Double
    let resetsAt: Date?
    func isCurrent(_ now: Date) -> Bool { resetsAt.map { $0 > now } ?? true }
}

struct Limits: Codable, Equatable {
    var fiveHour: LimitWindow?
    var sevenDay: LimitWindow?
    var capturedAt: Date
}

extension LimitWindow {
    var shownPercent: Int { Int(min(max(usedPercent, 0), 100).rounded()) }

    /// Same wording as Claude Code's /usage, such as "Resets Dec 30 at 12:30pm (America/New_York)".
    var resetText: String? { shortResetText.map { "\($0) (\(TimeZone.current.identifier))" } }

    /// The same without the time zone, for small spaces.
    var shortResetText: String? {
        guard let r = resetsAt else { return nil }
        let c = Calendar.current
        let sameYear = c.component(.year, from: r) == c.component(.year, from: Date())
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.amSymbol = "am"
        f.pmSymbol = "pm"
        f.dateFormat = (sameYear ? "MMM d" : "MMM d, yyyy") + " 'at' "
            + (c.component(.minute, from: r) == 0 ? "ha" : "h:mma")
        return "Resets \(f.string(from: r))"
    }
}

/// What the menu bar app hands to the desktop widget.
struct Snapshot: Codable, Equatable {
    var limits: Limits?
    var today: Tokens
    var week: Tokens

    static func file(home: URL) -> URL {
        home.appendingPathComponent("Library/Application Support/ClaudeUsage/snapshot.json")
    }

    static func load(home: URL) -> Snapshot? {
        guard let d = try? Data(contentsOf: file(home: home)) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: d)
    }

    func save(home: URL) throws {
        let f = Snapshot.file(home: home)
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: f, options: .atomic)
    }
}

/// Keeps the last reading of the plan limits. It comes from /usage (see PlanUsage.swift) or, optionally,
/// from the `rate_limits` data that Claude Code sends to a status line command.
enum LimitStore {
    static var file: URL {
        if let p = ProcessInfo.processInfo.environment["CLAUDE_USAGE_LIMITS_FILE"] { return URL(fileURLWithPath: p) }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/ClaudeUsage/limits.json")
    }

    static var folder: URL { file.deletingLastPathComponent() }

    static func save(_ l: Limits) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(l).write(to: file, options: .atomic)
    }

    static func load() -> Limits? {
        guard let d = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Limits.self, from: d)
    }

    static func parse(_ data: Data, now: Date = Date()) -> Limits? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let r = o["rate_limits"] as? [String: Any] else { return nil }
        func window(_ k: String) -> LimitWindow? {
            guard let w = r[k] as? [String: Any], let p = w["used_percentage"] as? NSNumber else { return nil }
            return LimitWindow(usedPercent: p.doubleValue,
                               resetsAt: (w["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) })
        }
        let l = Limits(fiveHour: window("five_hour"), sevenDay: window("seven_day"), capturedAt: now)
        return l.fiveHour == nil && l.sevenDay == nil ? nil : l
    }

    /// Runs as Claude Code's status line: saves only the limit percentages, then prints a short line.
    static func runStatusLine() {
        guard let l = parse(FileHandle.standardInput.readDataToEndOfFile()) else { return }
        save(l)
        print([l.fiveHour.map { "5h \(Int($0.usedPercent.rounded()))%" },
               l.sevenDay.map { "7d \(Int($0.usedPercent.rounded()))%" }].compactMap { $0 }.joined(separator: " · "))
    }
}

func short(_ n: Int) -> String {
    switch n {
    case 999_950...: return String(format: "%.1fM", Double(n) / 1e6)
    case 1_000...: return String(format: "%.1fk", Double(n) / 1e3)
    default: return "\(n)"
    }
}
