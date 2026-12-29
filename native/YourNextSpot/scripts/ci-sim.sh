#!/bin/zsh
# GitHub's runner only: makes and starts one iPhone simulator, small or large, and leaves its id in $SIM.
set -euo pipefail
runtime=$(xcrun simctl list runtimes -j | jq -r '[.runtimes[] | select(.isAvailable and .platform=="iOS")] | sort_by(.version|split(".")|map(tonumber)) | last | .identifier')
if [[ "$1" == small ]]; then want=("iPhone SE (3rd generation)" "iPhone 13 mini" "iPhone 12 mini" "iPhone 17e"); else want=("iPhone 18 Pro Max" "iPhone 17 Pro Max"); fi
for n in $want; do
  sim=$(xcrun simctl create "Chili $1" "$n" "$runtime" 2>/dev/null) && break || sim=""
done
[[ -n "$sim" ]] || { echo "No $1 iPhone for $runtime"; exit 1 }
echo "$n on ${runtime##*.}"
echo "SIM=$sim" >> "$GITHUB_ENV"
xcrun simctl bootstatus "$sim" -b >/dev/null
xcrun simctl location "$sim" set 25.2048,55.2708
