#!/bin/bash
# Builds "Claude Usage.app" next to this script. Installs nothing and changes no settings.
set -euo pipefail
cd "$(dirname "$0")"
app="build/Claude Usage.app"
# Raise both whenever a widget is added or changed: macOS may otherwise keep showing its old list of widgets.
version=0.2
build=2
mkdir -p "$app/Contents/MacOS"
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos13.0" Sources/*.swift -o "$app/Contents/MacOS/ClaudeUsage"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Claude Usage</string>
  <key>CFBundleIdentifier</key><string>local.claude-usage-widget</string>
  <key>CFBundleExecutable</key><string>ClaudeUsage</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
P

# The desktop widget. Signed first, so that its own entitlements stay.
ext="$app/Contents/PlugIns/ClaudeUsageWidget.appex"
mkdir -p "$ext/Contents/MacOS"
swiftc -O -swift-version 5 -parse-as-library -application-extension -target "$(uname -m)-apple-macos14.0" \
  -module-name ClaudeUsageWidget Sources/Core.swift Sources/Prices.swift Widget/*.swift \
  -Xlinker -e -Xlinker _NSExtensionMain -o "$ext/Contents/MacOS/ClaudeUsageWidget"
cp Widget/Info.plist "$ext/Contents/Info.plist"
for plist in "$app/Contents/Info.plist" "$ext/Contents/Info.plist"; do
  plutil -replace CFBundleShortVersionString -string "$version" "$plist"
  plutil -replace CFBundleVersion -string "$build" "$plist"
done
codesign --force --sign - --entitlements Widget/Widget.entitlements "$ext"
codesign --force --sign - "$app"
echo "Built: $PWD/$app"
echo "Start it with: open \"$PWD/$app\""
