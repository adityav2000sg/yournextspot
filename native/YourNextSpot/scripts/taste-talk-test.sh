#!/bin/bash
# The lines on a friend's page that say why you match. Runs without an iPhone (SWIFTC=/path/to/swiftc if it isn't on the PATH).
set -e
cd "$(dirname "$0")/.."; out=$(mktemp -d)
"${SWIFTC:-swiftc}" -parse-as-library Sources/TasteTalk.swift scripts/taste-talk-test.swift -o "$out/t" && "$out/t"
