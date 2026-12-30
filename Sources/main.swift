import Foundation

if CommandLine.arguments.contains("--statusline") {
    LimitStore.runStatusLine()
} else if CommandLine.arguments.contains("--limits") {
    switch PlanUsageReader().read() {
    case .success(let l): print("limits: \(l)")
    case .failure(let e): print("limits could not be read: \(e.message)"); exit(1)
    }
} else if CommandLine.arguments.contains("--print") {
    let s = LogReader().summary()
    print("logs found: \(s.logsFound)")
    print("today: \(s.today)")
    print("7 days: \(s.week)")
    print("at API list prices: today \(s.todayCost.text), 7 days \(s.weekCost.text)")
    for d in s.days { print("  \(d.day): \(d.tokens.main)") }
    for m in s.models { print("  \(m.model): \(m.tokens.main), \(m.cost.text)") }
    if let l = LimitStore.load() { print("limits: \(l)") } else { print("limits: not connected") }
} else {
    #if canImport(SwiftUI)
    ClaudeUsageApp.main()
    #else
    print("The menu bar app needs macOS. Use --print or --statusline here.")
    #endif
}
