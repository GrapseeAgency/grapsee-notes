#!/bin/bash
# Exact named native run on one newly created disposable simulator.
set -euo pipefail
label="$1";method="$2";appearance="$3"
DIR="$EVIDENCE/raw/$label";mkdir -p "$DIR"
if [ "$label" = compact ]; then DEVICE_NAME="iPhone SE (3rd generation)";else DEVICE_NAME="iPhone 16";fi
DEVICE="$(xcrun simctl list devicetypes --json | python3 -c 'import sys,json; print(next(x["identifier"] for x in json.load(sys.stdin)["devicetypes"] if x["name"] == sys.argv[1]))' "$DEVICE_NAME")"
RUNTIME="$(xcrun simctl list runtimes --json | python3 -c 'import sys,json; print(next(x["identifier"] for x in reversed(json.load(sys.stdin)["runtimes"]) if x["isAvailable"] and x["name"].startswith("iOS")))')"
printf '%s\n' "$RUNTIME" > "$EVIDENCE/runtime.txt"
if [ "$label" != compact ];then printf '%s\n' "$DEVICE" > "$EVIDENCE/device.txt";fi
UDID="$(xcrun simctl create "Paper Batch D $label" "$DEVICE" "$RUNTIME")"
cleanup(){
  xcrun simctl shutdown "$UDID" || true
  xcrun simctl delete "$UDID" || true
}
trap cleanup EXIT
xcrun simctl boot "$UDID";xcrun simctl bootstatus "$UDID" -b
xcrun simctl ui "$UDID" appearance "$appearance"
if [ "$label" = compact ];then
  xcrun simctl ui "$UDID" content_size accessibility-medium > "$DIR/content-size.txt"
  xcrun simctl ui "$UDID" content_size >> "$DIR/content-size.txt"
else
  xcrun simctl status_bar "$UDID" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 100
fi
status=0
(
  cd ios
  xcodebuild test-without-building -project GrapseeNotes.xcodeproj -scheme GrapseeNotes -configuration Debug -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath "$DERIVED" -parallel-testing-enabled NO "-only-testing:GrapseeNotesUITests/PaperBatchDJourneyUITests/$method" -resultBundlePath "$RUNNER_TEMP/paper-d-$label.xcresult" CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES
) 2>&1 | tee "$DIR/test.log" || status=$?
printf '%s\n' "$status" > "$DIR/xcodebuild-pipeline-status.txt"
python3 tools/paper_iphone_native_status.py "$DIR" || status=1
case_name="${label#*-}";if [ "$label" = compact ];then case_name=compact;fi
python3 tools/paper-d-native-proof.py "$DIR" --platform iphone --case "$case_name" --udid "$UDID" > "$DIR/diagnostic-d-observer.log" 2>&1 || status=1
printf '%s\n' "$status" > "$DIR/status.txt"
xcrun xcresulttool export attachments --path "$RUNNER_TEMP/paper-d-$label.xcresult" --output-path "$DIR" || true
# Actual failures are sealed independently, other native cases still run.
