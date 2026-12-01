#!/usr/bin/env bash
# Builds ExactSize, captures the six marketing screens on an iPhone (6.9-inch)
# and an iPad (13-inch) simulator with deterministic demo photos, composites the
# App Store screenshots, header and search artwork, validates everything and
# packages it. Needs macOS with Xcode 16 or later and python3.
#
#   scripts/marketing/generate-app-store-assets.sh
#
# Output: marketing/app-store/en-GB/ (see scripts/marketing/README.md).
# Environment: MARKETING_WORK_DIR (default build/marketing) for intermediates.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$ROOT/marketing/app-store/en-GB"
WORK="${MARKETING_WORK_DIR:-$ROOT/build/marketing}"
CAPTURES="$WORK/captures"
ZIP="$OUT/ExactSize-AppStore-Assets.zip"
PILLOW_VERSION="11.3.0"

log() { printf '\n==> %s\n' "$*"; }

rm -rf "$WORK"
mkdir -p "$CAPTURES"
xcodebuild -version

# ---------------------------------------------------------------- simulators
log "Choosing simulators"
read -r RUNTIME IPHONE_TYPE IPAD_TYPE < <(xcrun simctl list runtimes -j | python3 -c '
import json, sys
runtimes = [r for r in json.load(sys.stdin)["runtimes"] if r.get("platform") == "iOS" and r.get("isAvailable")]
runtimes.sort(key=lambda r: [int(x) for x in r["version"].split(".")])
if not runtimes:
    sys.exit("No iOS simulator runtime installed")
runtime = runtimes[-1]
types = {t["name"]: t["identifier"] for t in runtime.get("supportedDeviceTypes", [])}
def pick(preferred, prefix):
    for name in preferred:
        if name in types:
            return types[name]
    # Newest large model of the family as a fallback.
    names = sorted(n for n in types if n.startswith(prefix))
    if not names:
        sys.exit("No " + prefix + " simulator type for " + runtime["name"])
    return types[names[-1]]
iphone = pick(["iPhone 17 Pro Max", "iPhone 16 Pro Max", "iPhone 16 Plus", "iPhone 15 Pro Max"], "iPhone")
ipad = pick(["iPad Pro 13-inch (M5)", "iPad Pro 13-inch (M4)", "iPad Air 13-inch (M3)", "iPad Air 13-inch (M2)"], "iPad Pro")
print(runtime["identifier"], iphone, ipad)
')
echo "runtime: $RUNTIME"
echo "iPhone:  $IPHONE_TYPE"
echo "iPad:    $IPAD_TYPE"

IPHONE_UDID="$(xcrun simctl create "ExactSize Marketing iPhone" "$IPHONE_TYPE" "$RUNTIME")"
IPAD_UDID="$(xcrun simctl create "ExactSize Marketing iPad" "$IPAD_TYPE" "$RUNTIME")"
cleanup() {
  for udid in "$IPHONE_UDID" "$IPAD_UDID"; do
    xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
    xcrun simctl delete "$udid" >/dev/null 2>&1 || true
  done
}
trap cleanup EXIT

prepare_simulator() {
  local udid="$1"
  xcrun simctl boot "$udid" || true
  xcrun simctl bootstatus "$udid" -b
  xcrun simctl ui "$udid" appearance light || true
  xcrun simctl status_bar "$udid" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 \
    --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
}
prepare_simulator "$IPHONE_UDID"
prepare_simulator "$IPAD_UDID"

# --------------------------------------------------------------------- build
log "Building for testing (Debug: demo data is compiled out of Release)"
set -o pipefail
xcodebuild build-for-testing \
  -project "$ROOT/ExactSize.xcodeproj" \
  -scheme ExactSize \
  -destination "id=$IPHONE_UDID" \
  -derivedDataPath "$WORK/DerivedData" \
  CODE_SIGNING_ALLOWED=NO 2>&1 | tee "$WORK/build.log" | grep -E "error:|BUILD (SUCCEEDED|FAILED)" || true
grep -q "TEST BUILD SUCCEEDED\|BUILD SUCCEEDED" "$WORK/build.log" || { echo "Build failed; see $WORK/build.log"; exit 1; }

# ------------------------------------------------------------------- capture
capture() {
  local device="$1" udid="$2" attempt
  for attempt in 1 2; do
    log "Capturing $device screens (attempt $attempt)"
    rm -rf "$WORK/$device-$attempt.xcresult"
    if TEST_RUNNER_J2_MARKETING_OUTPUT="$CAPTURES" xcodebuild test-without-building \
        -project "$ROOT/ExactSize.xcodeproj" \
        -scheme ExactSize \
        -destination "id=$udid" \
        -derivedDataPath "$WORK/DerivedData" \
        -only-testing:ExactSizeUITests/MarketingCaptureTests \
        -resultBundlePath "$WORK/$device-$attempt.xcresult" \
        CODE_SIGNING_ALLOWED=NO 2>&1 | tee "$WORK/$device-$attempt.log" \
        | grep -E "Test Case .*(passed|failed|skipped)|error:|Executed|TEST (SUCCEEDED|FAILED)"; then
      recover_attachments "$device" "$WORK/$device-$attempt.xcresult"
      return 0
    fi
    recover_attachments "$device" "$WORK/$device-$attempt.xcresult"
    if [ "$(ls "$CAPTURES"/"$device"-0[1-6].png 2>/dev/null | wc -l | tr -d ' ')" = "6" ]; then
      return 0
    fi
  done
  echo "Capture failed on $device; see $WORK/$device-*.log"
  exit 1
}

# If the test runner couldn't write to the host folder, the same PNG and JSON
# files are attached to the result bundle: export them from there.
recover_attachments() {
  local device="$1" bundle="$2" export_dir="$WORK/attachments-$device"
  [ "$(ls "$CAPTURES"/"$device"-0[1-6].png 2>/dev/null | wc -l | tr -d ' ')" = "6" ] && return 0
  [ -d "$bundle" ] || return 0
  rm -rf "$export_dir" && mkdir -p "$export_dir"
  xcrun xcresulttool export attachments --path "$bundle" --output-path "$export_dir" >/dev/null 2>&1 || return 0
  python3 - "$export_dir" "$CAPTURES" "$device" <<'PY' || echo "Couldn't recover attachments from $bundle"
import json, re, shutil, sys
from pathlib import Path
source, target, device = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
manifest = json.loads((source / "manifest.json").read_text())
for test in manifest:
    for item in test.get("attachments", []):
        match = re.match(r"(%s-0[1-6])(\.json)?" % device, item.get("suggestedHumanReadableName", ""))
        if match:
            extension = ".json" if match.group(2) else ".png"
            destination = target / (match.group(1) + extension)
            if not destination.exists():
                shutil.copy(source / item["exportedFileName"], destination)
PY
  true
}

capture iphone "$IPHONE_UDID"
capture ipad "$IPAD_UDID"
ls -l "$CAPTURES"

# ----------------------------------------------------------------- composite
log "Compositing artwork"
python3 -m venv "$WORK/venv"
"$WORK/venv/bin/pip" install --quiet --disable-pip-version-check "pillow==$PILLOW_VERSION"
rm -rf "$OUT"
mkdir -p "$OUT"
ICON="$ROOT/ExactSize/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
"$WORK/venv/bin/python" "$ROOT/scripts/marketing/compose.py" --captures "$CAPTURES" --icon "$ICON" --out "$OUT"

log "Packaging"
(cd "$OUT" && rm -f "$ZIP" && zip -q -r -X "$ZIP" screenshots header search-results preview)

log "Validating"
"$WORK/venv/bin/python" "$ROOT/scripts/marketing/validate.py" --out "$OUT" --captures "$CAPTURES" --zip "$ZIP"
du -sh "$OUT" "$ZIP"
echo "Assets: $OUT"
