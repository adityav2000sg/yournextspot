#!/bin/bash
# Checks Sources/Periods.swift on any computer with Swift, Linux too. From native/YourNextSpot: scripts/periods-test.sh
set -e
cd "$(dirname "$0")/.."
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
{ echo "import Foundation"; sed -n '/^struct TripDay: /,/^}/p' Sources/TripCalendar.swift; } > "$t/TripDay.swift"
cp Sources/Periods.swift "$t/"; cp scripts/periods-test.swift "$t/main.swift"
"${SWIFTC:-swiftc}" -o "$t/run" "$t"/*.swift && "$t/run"
