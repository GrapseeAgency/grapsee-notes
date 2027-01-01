#!/bin/bash
# Exact synthetic original notebook, actual native Files interaction only.
set -euo pipefail
: "${EVIDENCE:?}" "${DERIVED:?}" "${RUNNER_TEMP:?}"
label="$1";case "$label" in Light) appearance=light;;Dark) appearance=dark;;*) exit 2;;esac
kind="$2";case "$kind" in cancel) METHOD=testActualNotebookBackupCancelAndReopen;;local) METHOD=testActualNotebookBackupLocalProviderSave;;*) exit 2;;esac
DIR="$EVIDENCE/raw/$label-$kind";mkdir -p "$DIR"
DEVICE="$(xcrun simctl list devicetypes --json | python3 -c 'import sys,json; print(next(x["identifier"] for x in json.load(sys.stdin)["devicetypes"] if x["name"]=="iPhone 16"))')"
RUNTIME="$(xcrun simctl list runtimes --json | python3 -c 'import sys,json; print(next(x["identifier"] for x in reversed(json.load(sys.stdin)["runtimes"]) if x["isAvailable"] and x["name"].startswith("iOS")))')"
UDID="$(xcrun simctl create "Paper notebook backup $label $kind" "$DEVICE" "$RUNTIME")";[[ "$UDID" =~ ^[A-Fa-f0-9-]{36}$ ]]
printf 'udid=%s\ndevice=%s\nruntime=%s\ntheme=%s\n' "$UDID" "$DEVICE" "$RUNTIME" "$label" > "$DIR/guest.txt"
observer="";cleanup(){ if [ -n "$observer" ];then touch "$DIR/observer-stop";wait "$observer" || true;fi;xcrun simctl shutdown "$UDID" || true;xcrun simctl delete "$UDID" || true; };trap cleanup EXIT
xcrun simctl boot "$UDID";xcrun simctl bootstatus "$UDID" -b
xcrun simctl ui "$UDID" appearance "$appearance";xcrun simctl ui "$UDID" appearance > "$DIR/appearance-before.txt";xcrun simctl ui "$UDID" content_size > "$DIR/content-size.txt"
xcrun simctl status_bar "$UDID" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 100
xcrun simctl list devices --json | python3 -c 'import sys,json; u=sys.argv[1]; print(json.dumps([x for xs in json.load(sys.stdin)["devices"].values() for x in xs if x["udid"]==u]))' "$UDID" > "$DIR/guest-before.json"
status=0;xcrun simctl get_app_container "$UDID" com.grapsee.notes app > "$DIR/preinstall.log" 2>&1 || status=$?;printf '%s\n' "$status" > "$DIR/preinstall-status.txt";test "$status" -ne 0
OBS=tools/paper_iphone_notebook_backup_observer.py
python3 "$OBS" initial "$UDID" "$DIR";python3 tools/paper_draft_desk_code_proof.py "$DERIVED" "$EVIDENCE/build.log" > "$DIR/code-before.json"
python3 "$OBS" observe "$UDID" "$DIR" > "$DIR/observer.log" 2>&1 &observer=$!
RESULT="$DIR/Native.xcresult";status=0
printf 'method=%s\ntheme=%s\n' "$METHOD" "$label" > "$DIR/instrument-request.txt"
(cd ios; xcodebuild test-without-building -project GrapseeNotes.xcodeproj -scheme GrapseeNotes -configuration Debug -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath "$DERIVED" -parallel-testing-enabled NO "-only-testing:GrapseeNotesUITests/PaperBatchDJourneyUITests/$METHOD" -resultBundlePath "$RESULT" CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES) 2>&1 | tee "$DIR/test.log" || status=$?
printf '%s\n' "$status" > "$DIR/xcodebuild-pipeline-status.txt";python3 tools/paper_iphone_native_status.py "$DIR" || status=1
touch "$DIR/observer-stop";wait "$observer" || status=1;observer=""
xcrun xcresulttool export attachments --path "$RESULT" --output-path "$DIR" || status=1
xcrun xcresulttool get test-results summary --path "$RESULT" > "$DIR/actual-xcresult-summary.json" || status=1
xcrun xcresulttool get test-results tests --path "$RESULT" > "$DIR/actual-xcresult-tests.json" || status=1
if [ ! -d "$RESULT" ] || [ -L "$RESULT" ];then status=1;fi
xcrun simctl ui "$UDID" appearance > "$DIR/appearance-after.txt" || status=1;python3 tools/paper_draft_desk_code_proof.py "$DERIVED" "$EVIDENCE/build.log" > "$DIR/code-after.json" || status=1
xcrun simctl shutdown "$UDID" > "$DIR/shutdown.log" 2>&1 || true;xcrun simctl delete "$UDID" > "$DIR/delete.log" 2>&1 || status=1
xcrun simctl list devices --json | python3 -c 'import sys,json; u=sys.argv[1]; print(json.dumps([x for xs in json.load(sys.stdin)["devices"].values() for x in xs if x["udid"]==u]))' "$UDID" > "$DIR/guest-after.json" || status=1
python3 -c 'import sys,json;assert json.load(open(sys.argv[1]))==[]' "$DIR/guest-after.json" || status=1
printf '%s\n' "$status" > "$DIR/status.txt";if [ "$status" = 0 ];then trap - EXIT;fi;exit "$status"
