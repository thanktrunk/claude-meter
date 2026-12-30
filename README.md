# Claude Usage

A small Mac menu bar app with desktop widgets that shows how much of your Claude Code limits you have used.

This is an unofficial project. It is not made or endorsed by Anthropic.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/panel-dark.png">
  <img src="docs/images/panel-light.png" alt="The menu bar panel with session and week limits, tokens, cost estimates and a 7-day chart" width="368">
</picture>

*All pictures here are rendered from the app's own views with sample data.*

## What it shows

- **Menu bar:** the percentage used of your current session, next to a gauge icon.
- **Panel** (click the icon): the current session and current week with their reset times, Claude Code tokens for
  today and the last 7 days, a chart per day, a list per model, and cost estimates.
- **Desktop widgets:** the same limits as bars or as round gauges.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/gauge-dark.png">
  <img src="docs/images/gauge-light.png" alt="The gauge widget in its small and medium sizes" width="576">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/bars-dark.png">
  <img src="docs/images/bars-light.png" alt="The bar widget in its small and medium sizes" width="576">
</picture>

*Rendered with sample data.*

The small size shows the current session. The medium size adds the current week and the time of the last reading.
Gauges turn orange from 75% used and red from 90%.

## Requirements

- macOS 13 or later for the menu bar app, macOS 14 or later for the widgets
- Apple's Command Line Tools (`xcode-select --install`); full Xcode is not needed
- Claude Code, installed and signed in on the same Mac

## Install

In Terminal, from this folder:

```bash
bash build.sh
mkdir -p ~/Applications
cp -R "build/Claude Usage.app" ~/Applications/
open ~/Applications/"Claude Usage.app"
```

To update, choose Quit in the panel and move the old app to the Trash before you copy the new one.
To start the app with your Mac, add it in System Settings > General > Login Items.

## Add a desktop widget

1. Open the app once.
2. Right-click the desktop and choose Edit Widgets.
3. Search for "Claude Usage" and drag **Claude Usage** (bars) or **Claude Usage Gauge** to the desktop.

Keep the menu bar app running: it supplies the numbers.

## How it works

- **Tokens** come from the logs that Claude Code keeps in `~/.claude/projects`. The app only reads them, once a
  minute. The large numbers are input + output + cache writes; cache reads are listed separately.
- **Limits** come from your own Claude Code. The app runs `claude -p "/usage"` when it opens, every 5 minutes and
  when you press Refresh. This uses no tokens, saves no session, and does not start your hooks, plugins or MCP
  servers. After a failure it waits 10, 20, then 40 minutes and keeps showing the last reading with its time.
- **Privacy:** the app itself makes no network requests and does not read your sign-in details. Claude Code contacts
  Anthropic to get the limits. The last readings are kept in `~/Library/Application Support/ClaudeUsage`.

## Cost estimates

Dollar amounts show what the tokens would cost at Claude API list prices. **They are not a bill:** a Claude plan has
a fixed price. The prices were read on 30 December 2026 from
[Anthropic's pricing page](https://platform.claude.com/docs/en/about-claude/pricing). They do not update by
themselves; change them in `Sources/Prices.swift`. Models without a known price are left out of the total.

## Limits and known issues

- Tokens and costs cover Claude Code on this Mac only, not claude.ai chats, cloud sessions or other computers.
- The app has no Apple developer signature. Build it on each Mac, because macOS may block a copy.
- If a new widget does not appear in the gallery, close and reopen the gallery, or log out and back in.
- The limits are read from the text of `/usage`. If a Claude Code update changes that text, the app says that it could
  not refresh the limits instead of guessing.

## Uninstall

1. Remove the widgets from the desktop and choose Quit in the panel.
2. Move `~/Applications/Claude Usage.app` and `~/Library/Application Support/ClaudeUsage` to the Trash.

## Development

```bash
bash test.sh          # test the /usage parser and the prices
bash build.sh         # build the app into build/
bash tools/render.sh  # draw the pictures again (macOS 14 or later)
```

To see the numbers in Terminal:

```bash
"build/Claude Usage.app/Contents/MacOS/ClaudeUsage" --print   # tokens, costs and the last limits
"build/Claude Usage.app/Contents/MacOS/ClaudeUsage" --limits  # ask Claude Code for the limits now
```

When you add or change a widget, raise `version` and `build` in `build.sh`. macOS may otherwise keep its old list.

| File | Purpose |
| --- | --- |
| `Sources/main.swift` | Start and command line options |
| `Sources/App.swift` | Menu bar icon and panel |
| `Sources/Core.swift` | Log reader and saved readings |
| `Sources/PlanUsage.swift` | Runs and reads `/usage` |
| `Sources/Prices.swift` | Price table and cost estimates |
| `Widget/Widget.swift` | The two widgets and their update schedule |
| `Widget/Bars.swift`, `Widget/Gauge.swift` | Widget views |
| `Widget/Info.plist`, `Widget/Widget.entitlements` | Widget settings and sandbox rights |
| `Tests/main.swift` | Tests |
| `tools/render/main.swift` | Draws the pictures with sample data |
