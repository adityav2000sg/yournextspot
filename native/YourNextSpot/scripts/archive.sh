#!/bin/zsh
# Archives Chili for the App Store, then checks the result. Nothing is uploaded.
#   native/YourNextSpot/scripts/archive.sh
# First the main paths are tapped through on a simulator (ui-check.sh). Skip with CHILI_UI_CHECKED=1 when they have just passed.
# The archive lands in Xcode's Organizer (listed as YourNextSpot). Exits non-zero if the build or any check fails.
set -euo pipefail
cd "${0:A:h}/.."
version=$(sed -nE 's/^ *MARKETING_VERSION: *"?([0-9.]+)"?.*/\1/p' project.yml | head -1)
build=$(sed -nE 's/^ *CURRENT_PROJECT_VERSION: *"?([0-9]+)"?.*/\1/p' project.yml | head -1)
commit=$(git rev-parse --short HEAD)
out="$HOME/Library/Developer/Xcode/Archives/$(date +%F)/Chili $version ($build) $commit.xcarchive"
# A fresh folder each time: texts left over from an older build would confuse the check.
derived=$(mktemp -d "${TMPDIR:-/tmp}/chili-archive.XXXXXX")
trap 'rm -rf "$derived"' EXIT
[[ -z "$(git status --porcelain -- .)" ]] || echo "note: there are uncommitted changes, so this archive isn't exactly $commit"

if [[ "${CHILI_UI_CHECKED:-}" == 1 ]]; then echo "note: skipping the simulator check, as asked"; else scripts/ui-check.sh; fi
# Every everyday screen is on the design system's scale (docs/ember/SYSTEM.md).
python3 scripts/design-check.py
xcodegen -q
echo "Archiving Chili $version ($build)…"
if ! xcodebuild archive -project YourNextSpot.xcodeproj -scheme YourNextSpot -configuration Release \
    -destination 'generic/platform=iOS' -archivePath "$out" -derivedDataPath "$derived" \
    -allowProvisioningUpdates COMPILER_INDEX_STORE_ENABLE=NO > "$derived/archive.log" 2>&1; then
  cp "$derived/archive.log" "${TMPDIR:-/tmp}/chili-archive.log"
  grep -E "error:" "$derived/archive.log" | sort -u | head -20 || true
  echo "The archive failed. Full log: ${TMPDIR:-/tmp}/chili-archive.log"
  exit 1
fi
python3 scripts/check-build.py "$out" --derived "$derived"
echo "Archive: $out"
