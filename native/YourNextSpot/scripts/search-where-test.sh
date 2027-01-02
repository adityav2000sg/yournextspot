#!/bin/bash
# "Nala, Mall of Emirates": which words are the place and which say where (Sources/SearchWhere.swift). Mac or Linux, seconds.
set -euo pipefail
cd "$(dirname "$0")/.."
t=$(mktemp -d); cp scripts/search-where-test.swift "$t/main.swift"
"${SWIFTC:-swiftc}" -swift-version 5 -o "$t/run" Sources/SearchWhere.swift Sources/SpotNames.swift "$t/main.swift"
"$t/run"
