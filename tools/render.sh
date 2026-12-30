#!/bin/bash
# Draws the pictures in docs/images from the app's own views with made-up numbers.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
mkdir -p docs/images
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" Sources/App.swift Sources/Core.swift Sources/Prices.swift \
  Sources/PlanUsage.swift Widget/Bars.swift Widget/Gauge.swift tools/render/main.swift -o "$out/render"
TZ=UTC "$out/render" docs/images -AppleLocale en_US
