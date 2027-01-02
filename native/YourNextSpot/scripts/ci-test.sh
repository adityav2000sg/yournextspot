#!/bin/zsh
# GitHub's runner only: runs the tests in $ONLY on $SIM from what was built, prints pass, fail and why, and nothing else.
set -uo pipefail
cd "${0:A:h}/.."
# Started earlier, so it could come up while the server did.
xcrun simctl bootstatus "$SIM" -b >/dev/null
xcrun simctl location "$SIM" set 25.2048,55.2708
# Two photos of our own to pick from: a new simulator hasn't always unpacked Apple's by the time a test opens the picker.
for i in 1 2 3 4 5; do
  xcrun simctl addmedia "$SIM" Resources/Assets.xcassets/News/News-plates.imageset/plates.jpg Resources/Assets.xcassets/News/News-pizza.imageset/*.jpg && break
  sleep 10
done
# A simulator's first minutes are slow enough to fail a test, so the app is opened once before the tests start.
xcrun simctl install "$SIM" build/Build/Products/Debug-iphonesimulator/YourNextSpot.app && xcrun simctl launch "$SIM" com.adityavaidya.chili -demo >/dev/null && sleep 45
xcrun simctl uninstall "$SIM" com.adityavaidya.chili
run=$(ls build/Build/Products/*.xctestrun | head -1)
only=(); for o in ${=ONLY}; do only+=("-only-testing:$o"); done
# Alerts can only be sent from outside the simulator, so these tests ask a small helper for them.
[[ "$ONLY" == *AlertPhoto* || "$ONLY" == *AddedAndSent* ]] && { python3 scripts/alert-host.py "$SIM" & sleep 2 }
log="$RUNNER_TEMP/test.log"
xcodebuild test-without-building -xctestrun "$run" -destination "id=$SIM" $only \
  -retry-tests-on-failure -test-iterations 2 > "$log" 2>&1 &
pid=$!
tail -n +1 -F "$log" 2>/dev/null | grep --line-buffered -E "^(STREET|CUT|EDGE|READ) |^Test Case .*(passed|failed|skipped)|error: -\[|Testing failed|xcodebuild: error" | sed -l "s#$PWD/##" &
t=$!
wait $pid; code=$?
sleep 2; kill $t 2>/dev/null
# A test that fails is tried once more. One that only passes the second time is counted as passed, and named.
names() { grep -E "^Test Case .*' $1" "$log" | sed -E "s/.*-\[[^ ]* ([A-Za-z0-9_]*)\].*/\1/" | sort -u }
n() { names "$1" | grep -c . }
bad=$(comm -23 <(names failed) <(names passed)); shaky=$(comm -12 <(names failed) <(names passed))
line="$(n passed) passed, $(grep -c . <<<"$bad") failed, $(n skipped) skipped"
{ echo "**${ONLY//ChiliUITests\//}**: $line"
  [[ -z "$bad" ]] || sed 's/^/- FAILED TWICE: /' <<<"$bad"
  [[ -z "$shaky" ]] || sed 's/^/- failed once, then passed: /' <<<"$shaky"; } | tee -a "$GITHUB_STEP_SUMMARY"
[[ $(n passed) -gt 0 || $code -ne 0 ]] || { echo "Nothing ran"; exit 1 }
[[ $code -eq 0 ]] || grep -qE "^Test Case .*failed" "$log" || tail -30 "$log"
exit $code
