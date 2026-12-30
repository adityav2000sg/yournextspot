#!/bin/bash
# Which websites a spot's photo may come from (Sources/SpotSite.swift). Runs on a Mac or on Linux, in seconds.
set -euo pipefail
cd "$(dirname "$0")/.."
t=$(mktemp -d); cp scripts/spot-site-test.swift "$t/main.swift"
swiftc -swift-version 5 -o "$t/run" Sources/SpotSite.swift "$t/main.swift"
"$t/run"
