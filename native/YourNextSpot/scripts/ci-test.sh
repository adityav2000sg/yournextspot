#!/bin/zsh
# GitHub's runner only: runs the tests in $ONLY on $SIM from what was built, prints pass, fail and why, and nothing else.
set -uo pipefail
cd "${0:A:h}/.."
run=$(ls build/Build/Products/*.xctestrun | head -1)
only=(); for o in ${=ONLY}; do only+=("-only-testing:$o"); done
log="$RUNNER_TEMP/test.log"
# Started earlier, so it could come up while the server did.
xcrun simctl bootstatus "$SIM" -b >/dev/null
xcrun simctl location "$SIM" set 25.2048,55.2708
xcodebuild test-without-building -xctestrun "$run" -destination "id=$SIM" $only > "$log" 2>&1 &
pid=$!
tail -n +1 -F "$log" 2>/dev/null | grep --line-buffered -E "^Test Case .*(passed|failed|skipped)|error: -\[|Testing failed|xcodebuild: error" | sed -l "s#$PWD/##" &
t=$!
wait $pid; code=$?
sleep 2; kill $t 2>/dev/null
n() { grep -cE "^Test Case .*$1" "$log" }
line="$(n passed) passed, $(n failed) failed, $(n skipped) skipped"
echo "$line"
{ echo "**${ONLY//ChiliUITests\//}**: $line"; grep -E "^Test Case .*failed" "$log" | sed -E "s/.*-\[(.*)\].*/- \1/" | sort -u; } >> "$GITHUB_STEP_SUMMARY"
[[ $(n passed) -gt 0 || $code -ne 0 ]] || { echo "Nothing ran"; exit 1 }
[[ $code -eq 0 ]] || grep -qE "^Test Case .*failed" "$log" || tail -30 "$log"
exit $code
