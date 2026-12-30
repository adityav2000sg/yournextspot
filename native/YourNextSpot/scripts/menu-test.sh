#!/bin/bash
# Reading menus out of pages, PDFs and photos (Sources/MenuText.swift). Runs on a Mac or on Linux, in seconds.
set -euo pipefail
cd "$(dirname "$0")/.."
t=$(mktemp -d); cp scripts/menu-test.swift "$t/main.swift"
swiftc -swift-version 5 -o "$t/run" Sources/MenuText.swift "$t/main.swift"
"$t/run"
