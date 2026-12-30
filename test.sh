#!/bin/bash
# Tests the /usage parser and the prices. Starts nothing and changes no settings.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
swiftc -swift-version 5 Sources/Core.swift Sources/Prices.swift Sources/PlanUsage.swift Tests/main.swift -o build/tests
build/tests
