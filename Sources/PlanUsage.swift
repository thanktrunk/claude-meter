import Foundation

struct PlanUsageError: Error { let message: String }

/// Asks the installed Claude Code for the plan limits with its local /usage command.
/// The widget itself reads no sign-in details and contacts no server.
final class PlanUsageReader {
    /// A Claude Code version that did not treat /usage as a local command. It is not asked again.
    private var refused: String?

    static let arguments = [
        "-p", "/usage", "--output-format", "json",
        "--no-session-persistence",                      // leaves no session files behind
        "--safe-mode", "--strict-mcp-config", "--setting-sources", "",  // no hooks, plugins or MCP servers
        "--no-chrome", "--tools", "",
        // Not a real model: if /usage were ever taken as a prompt, it would fail without using tokens.
        "--model", "claude-usage-widget-no-model",
    ]

    /// Apps do not get the shell's PATH, so look in the usual places.
    static func findClaude() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude",
                "\(home)/.claude/local/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
            .map { URL(fileURLWithPath: $0).resolvingSymlinksInPath() }
    }

    /// Blocks for a few seconds, so call it off the main thread and never twice at once.
    func read(timeout: TimeInterval = 30) -> Result<Limits, PlanUsageError> {
        guard let claude = Self.findClaude() else { return .failure(.init(message: "Claude Code was not found.")) }
        let modified = (try? FileManager.default.attributesOfItem(atPath: claude.path))?[.modificationDate] as? Date
        let version = "\(claude.path) \(modified?.timeIntervalSince1970 ?? 0)"
        if refused == version {
            return .failure(.init(message: "This Claude Code version does not support reading limits."))
        }

        let folder = LimitStore.folder.appendingPathComponent("probe")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let own = ProcessInfo.processInfo.environment
        var env = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"]
        for k in ["HOME", "USER", "LOGNAME", "TMPDIR", "CLAUDE_CONFIG_DIR"] { env[k] = own[k] }

        let p = Process(), out = Pipe()
        p.executableURL = claude
        p.arguments = Self.arguments
        p.currentDirectoryURL = folder
        p.environment = env
        p.standardInput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.standardOutput = out
        do { try p.run() } catch { return .failure(.init(message: "Claude Code could not be started.")) }

        let stop = DispatchWorkItem { if p.isRunning { p.terminate() } }
        let kill9 = DispatchWorkItem { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: stop)
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout + 3, execute: kill9)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        stop.cancel()
        kill9.cancel()
        if p.terminationReason == .uncaughtSignal { return .failure(.init(message: "Claude Code took too long to answer.")) }

        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failure(.init(message: "Claude Code gave no usable answer."))
        }
        guard Self.wasLocal(o) else {
            refused = version
            return .failure(.init(message: "This Claude Code version does not support reading limits."))
        }
        guard o["is_error"] as? Bool == false, let text = o["result"] as? String,
              let limits = PlanUsageText.parse(text) else {
            return .failure(.init(message: "Claude Code's answer had no readable limits."))
        }
        return .success(limits)
    }

    /// True only if no model turn, token or cost was recorded.
    static func wasLocal(_ o: [String: Any]) -> Bool {
        guard let turns = o["num_turns"] as? NSNumber, turns.intValue == 0,
              let cost = o["total_cost_usd"] as? NSNumber, cost.doubleValue == 0,
              let u = o["usage"] as? [String: Any] else { return false }
        return ["input_tokens", "output_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"]
            .allSatisfy { (u[$0] as? NSNumber)?.intValue == 0 }
    }
}

/// Reads the two limit lines of /usage. Returns nil rather than guess.
enum PlanUsageText {
    static func parse(_ text: String, now: Date = Date()) -> Limits? {
        let lines = text.components(separatedBy: .newlines)
        guard let five = window("Current session: ", lines, now),
              let seven = window("Current week (all models): ", lines, now) else { return nil }
        return Limits(fiveHour: five, sevenDay: seven, capturedAt: now)
    }

    private static func window(_ heading: String, _ lines: [String], _ now: Date) -> LimitWindow? {
        guard let line = lines.map({ $0.trimmingCharacters(in: .whitespaces) }).first(where: { $0.hasPrefix(heading) }),
              let used = line.range(of: "% used"),
              let percent = Double(line[line.index(line.startIndex, offsetBy: heading.count)..<used.lowerBound]),
              (0...100).contains(percent) else { return nil }
        guard let r = line.range(of: "resets ", options: .caseInsensitive) else {
            return LimitWindow(usedPercent: percent, resetsAt: nil)
        }
        guard let reset = date(String(line[r.upperBound...]), now) else { return nil }
        return LimitWindow(usedPercent: percent, resetsAt: reset)
    }

    /// "Dec 30 at 12:30pm (America/New_York)", "Jan 1, 2027 at 3am (America/New_York)" or "12:30pm (America/New_York)".
    static func date(_ s: String, _ now: Date) -> Date? {
        guard s.hasSuffix(")"), let open = s.range(of: " (", options: .backwards),
              let zone = TimeZone(identifier: String(s[open.upperBound...].dropLast())) else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        f.isLenient = false
        f.amSymbol = "am"
        f.pmSymbol = "pm"
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let when = String(s[..<open.lowerBound])
        let clock = when.contains(":") ? "h:mma" : "ha"
        guard let at = when.range(of: " at ") else {   // time only: its next occurrence
            f.dateFormat = "yyyy-M-d " + clock
            return [0, 1].compactMap { n -> Date? in
                let c = cal.dateComponents([.year, .month, .day], from: cal.date(byAdding: .day, value: n, to: now)!)
                return f.date(from: "\(c.year!)-\(c.month!)-\(c.day!) \(when)")
            }.first { $0 > now }
        }
        let day = when[..<at.lowerBound], time = when[at.upperBound...]
        f.dateFormat = "MMM d, yyyy " + clock
        if day.contains(",") { return f.date(from: "\(day) \(time)") }
        let year = cal.component(.year, from: now)      // no year given: the closest one
        return [year - 1, year, year + 1].compactMap { f.date(from: "\(day), \($0) \(time)") }
            .min { abs($0.timeIntervalSince(now)) < abs($1.timeIntervalSince(now)) }
    }
}

enum RetryWait {
    /// Minutes until the next automatic reading after this many failures in a row.
    static func minutes(_ failures: Int) -> Int { [5, 10, 20, 40][min(max(failures, 0), 3)] }
}
