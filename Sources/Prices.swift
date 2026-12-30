import Foundation

/// What tokens would cost at Anthropic's API list prices, in US dollars. An estimate, not a bill:
/// Claude plans are paid separately. Source, read on 2026-12-30:
/// https://platform.claude.com/docs/en/about-claude/pricing
struct Cost: Equatable {
    var usd = 0.0
    /// True if some tokens came from a model without a known price, so the real value is higher.
    var incomplete = false

    static func + (a: Cost, b: Cost) -> Cost { Cost(usd: a.usd + b.usd, incomplete: a.incomplete || b.incomplete) }

    var text: String {
        if usd == 0 && incomplete { return "no price" }
        return usd > 0 && usd < 0.01 ? "< $0.01" : String(format: "≈ $%.2f", usd)
    }
}

enum Prices {
    private struct Price { let input, output, cacheRead: Double; var fast = false }   // per million tokens

    /// Too old for the US-only surcharge, which exists for Claude 4.6 and later.
    private static let before46: Set = ["claude-opus-4-5", "claude-opus-4-1", "claude-opus-4",
                                        "claude-sonnet-4-5", "claude-sonnet-4", "claude-haiku-4-5"]

    private static let table: [String: Price] = [
        "claude-fable-5-2": Price(input: 8, output: 40, cacheRead: 0.20, fast: true),
        "claude-mythos-5-2": Price(input: 8, output: 40, cacheRead: 0.20, fast: true),
        "claude-fable-5-1": Price(input: 10, output: 50, cacheRead: 0.25),
        "claude-mythos-5-1": Price(input: 10, output: 50, cacheRead: 0.25),
        "claude-fable-5": Price(input: 10, output: 50, cacheRead: 1),
        "claude-mythos-5": Price(input: 10, output: 50, cacheRead: 1),
        "claude-opus-5-6": Price(input: 4, output: 20, cacheRead: 0.20, fast: true),
        "claude-opus-5-5": Price(input: 4, output: 20, cacheRead: 0.20, fast: true),
        "claude-opus-5": Price(input: 5, output: 25, cacheRead: 0.50, fast: true),
        "claude-opus-4-8": Price(input: 5, output: 25, cacheRead: 0.50),
        "claude-opus-4-7": Price(input: 5, output: 25, cacheRead: 0.50),
        "claude-opus-4-6": Price(input: 5, output: 25, cacheRead: 0.50),
        "claude-opus-4-5": Price(input: 5, output: 25, cacheRead: 0.50),
        "claude-opus-4-1": Price(input: 15, output: 75, cacheRead: 1.50),
        "claude-opus-4": Price(input: 15, output: 75, cacheRead: 1.50),
        "claude-sonnet-5-6": Price(input: 2, output: 10, cacheRead: 0.10),
        "claude-sonnet-5-5": Price(input: 2, output: 10, cacheRead: 0.10),
        "claude-sonnet-5": Price(input: 2, output: 10, cacheRead: 0.20),
        "claude-sonnet-4-6": Price(input: 3, output: 15, cacheRead: 0.30),
        "claude-sonnet-4-5": Price(input: 3, output: 15, cacheRead: 0.30),
        "claude-sonnet-4": Price(input: 3, output: 15, cacheRead: 0.30),
        "claude-haiku-5-5": Price(input: 0.10, output: 0.50, cacheRead: 0.01),
        "claude-haiku-4-5": Price(input: 1, output: 5, cacheRead: 0.10),
    ]

    /// `usage` is the usage record of one response, as Claude Code logs it.
    static func cost(model: String, tokens t: Tokens, usage: [String: Any]) -> Cost {
        let name = model.replacingOccurrences(of: #"(-20\d{6})?(\[1m\])?$"#, with: "", options: .regularExpression)
        let fast = usage["speed"] as? String == "fast"
        guard let p = table[name], p.fast || !fast else { return Cost(usd: 0, incomplete: t != Tokens()) }
        let creation = usage["cache_creation"] as? [String: Any]
        let hour = min((creation?["ephemeral_1h_input_tokens"] as? NSNumber)?.intValue ?? 0, t.cacheWrite)
        // Cache writes cost 1.25 times the input price for 5 minutes and 2 times for 1 hour.
        var usd = Double(t.input) * p.input + Double(t.output) * p.output + Double(t.cacheRead) * p.cacheRead
            + Double(t.cacheWrite - hour) * p.input * 1.25 + Double(hour) * p.input * 2
        if fast { usd *= 2 }
        if name == "claude-haiku-5-5", t.input + t.cacheRead + t.cacheWrite > 100_000 { usd *= 5 }
        if usage["inference_geo"] as? String == "us", !before46.contains(name) { usd *= 1.1 }
        let searches = ((usage["server_tool_use"] as? [String: Any])?["web_search_requests"] as? NSNumber)?.doubleValue ?? 0
        return Cost(usd: usd / 1e6 + searches * 0.01, incomplete: false)
    }
}
