#!/bin/zsh
# The main paths, tapped through on a simulator: first open, log (with a photo), edit, delete, search, map, and the free picks and test purchases, and shared visits as two people.
#   native/YourNextSpot/scripts/ui-check.sh [simulator id]
# Uses a simulator that's already booted unless you name one. The shared-visit tests need our server running on this Mac
# (server/, not production) at CHILI_API, http://localhost:8099 by default; without it they're skipped, and this says so.
set -euo pipefail
cd "${0:A:h}/.."
sim=${1:-$(xcrun simctl list devices booted -j | python3 -c 'import json,sys; print(next((d["udid"] for r in json.load(sys.stdin)["devices"].values() for d in r if "iPhone" in d.get("deviceTypeIdentifier","")), ""))')}
[[ -n "$sim" ]] || { echo "ui-check: boot an iPhone simulator first, or name one"; exit 1 }
api=${CHILI_API:-http://localhost:8099}
log="${TMPDIR:-/tmp}/chili-ui-check.log"
curl -s -m 3 -o /dev/null "$api" || echo "note: no server at $api, so the shared-visit tests will be skipped"
xcodegen -q
echo "Tapping through the main paths (about 30 minutes)…"
if ! TEST_RUNNER_CHILI_API=$api xcodebuild test -project YourNextSpot.xcodeproj -scheme YourNextSpot -destination "id=$sim" \
    -only-testing:ChiliUITests/FirstOpenUITests -only-testing:ChiliUITests/ProPicksUITests -only-testing:ChiliUITests/SharedVisitUITests -only-testing:ChiliUITests/LogVisitUITests > "$log" 2>&1; then
  grep -E "error:|Test Case .*failed" "$log" | sort -u | head -20 || true
  echo "The main paths don't all work. Full log: $log"
  exit 1
fi
echo "✓ $(grep -cE 'Test Case .*passed' "$log") passed, $(grep -cE 'Test Case .*skipped' "$log" || true) skipped"
