#!/bin/zsh
# How many real spots get a real, free photo from their own website, with the app's own code.
#   scripts/photo-measure.sh [spots per kind per city, default 6] [folder for the pictures found]
set -euo pipefail
cd "${0:A:h}/.."
out=${2:-$(mktemp -d)}; mkdir -p "$out"
bin=$(mktemp -d)/photo-measure
xcrun swiftc -O -swift-version 5 Sources/SitePhotos.swift Sources/SpotSite.swift scripts/photo-measure/main.swift -o "$bin"
"$bin" "${1:-6}" "$out"
echo "pictures: $out"
