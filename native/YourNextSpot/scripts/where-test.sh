#!/bin/bash
# Which place you're at, and which day (Sources/WhereYouAre.swift). Runs on a Mac or on Linux, in seconds.
set -euo pipefail
cd "$(dirname "$0")/.."
t=$(mktemp -d); cp scripts/where-test.swift "$t/main.swift"
swiftc -swift-version 5 -o "$t/run" Sources/WhereYouAre.swift "$t/main.swift"
"$t/run"
