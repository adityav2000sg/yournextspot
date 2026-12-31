#!/bin/sh
# The map's names, from the street to the world. Needs only a Swift compiler, on Linux or a Mac: no iPhone, no signal.
cd "$(dirname "$0")/.." && T=$(mktemp -d) && cp scripts/map-name-test.swift "$T/main.swift" &&
swiftc -O -swift-version 5 -o "$T/t" Sources/MapSense.swift Sources/CityShape.swift "$T/main.swift" && "$T/t"
