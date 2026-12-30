#!/bin/zsh
# How often is Chili right about real photos? On a Mac with Xcode, for photos somebody has chosen for this themselves.
#   scripts/past-check.sh <folder of photos> [path to YourNextSpot.app built for the simulator]
# The photos stay on this Mac: the app reads the folder, and a page opens to mark each answer right or wrong. Apple Maps is
# asked what's around the places they were taken, as it is on a phone. Nothing goes to Chili's server.
# In Photos, use File > Export > Export Unmodified Original, or the location is lost.
set -euo pipefail
folder="${1:?Which folder of photos?}"; folder="${folder:A}"
app="${2:-${0:A:h}/../build/Build/Products/Debug-iphonesimulator/YourNextSpot.app}"
[[ -d "$folder" && -d "$app" ]] || { echo "No folder, or no built app at $app"; exit 1; }
# An iPhone of its own, so nobody else's test is touched.
name="Chili photo check"
id=$(xcrun simctl list devices available | sed -nE "s/^ *$name \(([0-9A-F-]{36})\).*/\1/p" | head -1)
[[ -n "$id" ]] || id=$(xcrun simctl create "$name" "$(xcrun simctl list devicetypes | sed -nE 's/^iPhone [0-9]+ \((.*)\)$/\1/p' | tail -1)")
xcrun simctl bootstatus "$id" -b >/dev/null
page="$folder/chili-check.html"; before=$(stat -f %m "$page" 2>/dev/null || echo 0)
xcrun simctl install "$id" "$app"
xcrun simctl launch --terminate-running-process "$id" com.adityavaidya.chili -demo -onboarded YES -whatsnew.seen 9 -import -pastFolder "$folder" >/dev/null
echo "Reading the photos. Thirty take about five minutes."
for i in {1..240}; do
  [[ "$(stat -f %m "$page" 2>/dev/null || echo 0)" != "$before" ]] && { open "$page"; echo "Done: $page"; exit 0; }
  sleep 5
done
echo "No answer after 20 minutes"; exit 1
