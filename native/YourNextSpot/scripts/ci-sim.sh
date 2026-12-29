#!/bin/zsh
# GitHub's runner only: makes and starts one iPhone simulator, small or large, and leaves its id in $SIM.
set -euo pipefail
if [[ "$1" == small ]]; then want=("iPhone SE (3rd generation)" "iPhone 13 mini" "iPhone 12 mini" "iPhone 17e"); else want=("iPhone 18 Pro Max" "iPhone 17 Pro Max"); fi
runtimes=$(xcrun simctl list runtimes -j)
for n in $want; do
  # The newest iOS that has this phone: there can be two of the same version, one of them for other models only.
  runtime=$(jq -r --arg n "$n" '[.runtimes[] | select(.isAvailable and .platform=="iOS" and any(.supportedDeviceTypes[]; .name==$n))] | sort_by(.version|split(".")|map(tonumber)) | last | .identifier // empty' <<<"$runtimes")
  [[ -n "$runtime" ]] && sim=$(xcrun simctl create "Chili $1" "$n" "$runtime") && break
done
[[ -n "${sim:-}" ]] || { echo "No $1 iPhone here"; exit 1 }
echo "$n on ${runtime##*.}"
echo "SIM=$sim" >> "$GITHUB_ENV"
xcrun simctl boot "$sim"
