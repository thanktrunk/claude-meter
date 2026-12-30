import Foundation

// Run with: bash test.sh
var failed = 0
func check(_ name: String, _ ok: Bool) { print(ok ? "ok   " : "FAIL ", name); if !ok { failed += 1 } }
let now = Date(timeIntervalSince1970: 1_798_639_200)   // 2026-12-30 09:00 in America/New_York

let real = """
Current session: 42% used · 1h 30m of 5h · resets Dec 30 at 12:30pm (America/New_York)
Current week (all models): 67% used · day 5 of 7 · resets Jan 1, 2027 at 3am (America/New_York)
"""
let l = PlanUsageText.parse(real, now: now)
check("session percent", l?.fiveHour?.usedPercent == 42)
check("session reset", l?.fiveHour?.resetsAt?.timeIntervalSince1970 == 1_798_651_800)
check("week percent", l?.sevenDay?.usedPercent == 67)
check("week reset", l?.sevenDay?.resetsAt?.timeIntervalSince1970 == 1_798_790_400)
check("other time zone", PlanUsageText.date("Dec 30 at 5:30pm (UTC)", now)?.timeIntervalSince1970 == 1_798_651_800)
check("no year, across new year", PlanUsageText.date("Jan 1 at 3am (America/New_York)", now)?.timeIntervalSince1970 == 1_798_790_400)
check("time only", PlanUsageText.date("12:30pm (America/New_York)", now)?.timeIntervalSince1970 == 1_798_651_800)
check("unknown zone refused", PlanUsageText.date("Dec 30 at 3:30am (Mars/Base)", now) == nil)
check("missing week refused", PlanUsageText.parse("Current session: 42% used", now: now) == nil)
check("bad percent refused", PlanUsageText.parse(real.replacingOccurrences(of: "67%", with: "lots%"), now: now) == nil)
check("bad reset refused", PlanUsageText.parse(real.replacingOccurrences(of: "12:30pm", with: "soon"), now: now) == nil)
let zero: [String: Any] = ["input_tokens": 0, "output_tokens": 0, "cache_creation_input_tokens": 0, "cache_read_input_tokens": 0]
check("local command accepted", PlanUsageReader.wasLocal(["num_turns": 0, "total_cost_usd": 0, "usage": zero]))
check("model turn refused", !PlanUsageReader.wasLocal(["num_turns": 1, "total_cost_usd": 0, "usage": zero]))
check("missing fields refused", !PlanUsageReader.wasLocal([:]))
check("retry waits", [0, 1, 2, 3, 9].map(RetryWait.minutes) == [5, 10, 20, 40, 40])
func usd(_ m: String, _ t: Tokens, _ u: [String: Any] = [:]) -> Double { Prices.cost(model: m, tokens: t, usage: u).usd }
func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }
let mil = 1_000_000
check("opus 5.6 prices", near(usd("claude-opus-5-6", Tokens(input: mil, output: mil, cacheWrite: mil, cacheRead: mil)), 4 + 20 + 5 + 0.2))
check("1h cache write", near(usd("claude-opus-5-6", Tokens(cacheWrite: mil), ["cache_creation": ["ephemeral_1h_input_tokens": mil]]), 8))
check("dated and [1m] names", near(usd("claude-haiku-4-5-20251001", Tokens(input: mil)), 1) && near(usd("claude-opus-5-6[1m]", Tokens(input: mil)), 4))
check("fast, US, long Haiku", near(usd("claude-opus-5-5", Tokens(output: mil), ["speed": "fast"]), 40)
    && near(usd("claude-opus-5-5", Tokens(output: mil), ["inference_geo": "us"]), 22)
    && near(usd("claude-haiku-5-5", Tokens(cacheRead: mil)), 0.05)
    && near(usd("claude-haiku-5-5", Tokens(output: 1000, cacheRead: 100_000)), 0.0015))
check("fast without a price, search", Prices.cost(model: "claude-sonnet-5-6", tokens: Tokens(input: 1), usage: ["speed": "fast"]).incomplete
    && near(usd("claude-opus-5-6", Tokens(), ["server_tool_use": ["web_search_requests": 2]]), 0.02))
check("no US surcharge before 4.6", near(usd("claude-haiku-4-5", Tokens(input: mil), ["inference_geo": "us"]), 1))
check("opus 5 is not opus 5.6", near(usd("claude-opus-5", Tokens(input: mil)), 5))
check("unknown model is marked", Prices.cost(model: "new-model", tokens: Tokens(input: 1), usage: [:]).text == "no price")
exit(failed == 0 ? 0 : 1)
