#!/bin/bash
# One exact disposable iPhone for both actual process phases. No reinstall/erase between phases.
set -euo pipefail
: "${EVIDENCE:?}" "${DERIVED:?}" "${RUNNER_TEMP:?}"
label="$1";case "$label" in Light) appearance=light;;Dark) appearance=dark;;*) exit 2;;esac
DIR="$EVIDENCE/raw/$label";mkdir -p "$DIR/phase1" "$DIR/phase2"
METHOD1=testActualActiveRecoveryPhase1HostTermination;METHOD2=testActualActiveRecoveryPhase2Resume
OBS=tools/paper_iphone_active_recovery_observer.py
DEVICE="$(xcrun simctl list devicetypes --json | python3 -c 'import sys,json; print(next(x["identifier"] for x in json.load(sys.stdin)["devicetypes"] if x["name"]=="iPhone 16"))')"
RUNTIME="$(xcrun simctl list runtimes --json | python3 -c 'import sys,json; print(next(x["identifier"] for x in reversed(json.load(sys.stdin)["runtimes"]) if x["isAvailable"] and x["name"].startswith("iOS")))')"
UDID="$(xcrun simctl create "Paper active recovery $label" "$DEVICE" "$RUNTIME")"
[[ "$UDID" =~ ^[A-Fa-f0-9-]{36}$ ]]
printf 'udid=%s\ndevice=%s\nruntime=%s\ntheme=%s\n' "$UDID" "$DEVICE" "$RUNTIME" "$label" > "$DIR/guest.txt"
observer="";observer_phase="";p1="";ready_host=""
cleanup_failure(){
  if [ -n "$ready_host" ];then kill "$ready_host" 2>/dev/null || true;wait "$ready_host" || true;fi
  if [ -n "$observer" ];then touch "$DIR/observer-stop-$observer_phase";wait "$observer" || true;fi
  if [ -n "$p1" ];then kill "$p1" 2>/dev/null || true;wait "$p1" || true;fi
  xcrun simctl shutdown "$UDID" || true;xcrun simctl delete "$UDID" || true
}
trap cleanup_failure EXIT
xcrun simctl boot "$UDID";xcrun simctl bootstatus "$UDID" -b
xcrun simctl ui "$UDID" appearance "$appearance"
xcrun simctl ui "$UDID" appearance > "$DIR/appearance-before.txt"
xcrun simctl ui "$UDID" content_size > "$DIR/content-size.txt"
xcrun simctl status_bar "$UDID" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 100
xcrun simctl list devices --json | python3 -c 'import sys,json; u=sys.argv[1]; print(json.dumps([x for xs in json.load(sys.stdin)["devices"].values() for x in xs if x["udid"]==u]))' "$UDID" > "$DIR/guest-before.json"
status=0;xcrun simctl get_app_container "$UDID" com.grapsee.notes app > "$DIR/preinstall.log" 2>&1 || status=$?
printf '%s\n' "$status" > "$DIR/preinstall-status.txt";test "$status" -ne 0
python3 "$OBS" initial "$UDID" "$DIR"
python3 tools/paper_draft_desk_code_proof.py "$DERIVED" "$EVIDENCE/build.log" > "$DIR/code-before.json"
python3 - "$DERIVED" <<'PY' > "$DIR/runner-identity.json"
import hashlib,json,plistlib,sys
from pathlib import Path
root=Path(sys.argv[1])/'Build/Products/Debug-iphonesimulator';q=list(root.glob('*UITests-Runner.app/Info.plist'));assert len(q)==1 and q[0].is_file() and not q[0].is_symlink();b=q[0].read_bytes();v=plistlib.loads(b);assert v['CFBundleIdentifier']=='com.grapsee.notes.uitests.xctrunner';print(json.dumps(dict(bundleID=v['CFBundleIdentifier'],infoSHA256=hashlib.sha256(b).hexdigest(),bytes=len(b)),sort_keys=True))
PY
run_native(){
  local phase="$1" method="$2" dest="$DIR/$phase" result="$dest/Native.xcresult" actual=0
  printf 'method=%s\ntheme=%s\n' "$method" "$label" > "$dest/instrument-request.txt"
  (
    cd ios
    xcodebuild test-without-building -project GrapseeNotes.xcodeproj -scheme GrapseeNotes -configuration Debug -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath "$DERIVED" -parallel-testing-enabled NO "-only-testing:GrapseeNotesUITests/PaperBatchDJourneyUITests/$method" -resultBundlePath "$result" CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES
  ) 2>&1 | tee "$dest/test.log" || actual=$?
  printf '%s\n' "$actual" > "$dest/xcodebuild-pipeline-status.txt"
  python3 tools/paper_iphone_native_status.py "$dest" || actual=1
  xcrun xcresulttool export attachments --path "$result" --output-path "$dest" || actual=1
  xcrun xcresulttool get test-results summary --path "$result" > "$dest/actual-xcresult-summary.json" || actual=1
  xcrun xcresulttool get test-results tests --path "$result" > "$dest/actual-xcresult-tests.json" || actual=1
  # Preserve the complete original result bundle for this exact method.
  python3 - "$result" <<'PYBUNDLE' > "$dest/actual-xcresult-inventory.json" || actual=1
import hashlib,json,sys
from pathlib import Path
r=Path(sys.argv[1]);assert r.is_dir() and not r.is_symlink();files={}
for p in sorted(r.rglob('*')):
    assert not p.is_symlink()
    if p.is_file():
        with p.open('rb') as f:files[str(p.relative_to(r))]=dict(bytes=p.stat().st_size,sha256=hashlib.file_digest(f,'sha256').hexdigest())
    else:assert p.is_dir()
assert 'Info.plist' in files and len(files)>2 and sum(x['bytes'] for x in files.values())>0
print(json.dumps(files,sort_keys=True))
PYBUNDLE
  printf '%s\n' "$actual" > "$dest/status.txt"
  [ "$actual" = 0 ]
}
phase1_ok=0;phase2_ok=0
python3 "$OBS" observe "$UDID" "$DIR" --phase phase1 > "$DIR/phase1-observer.log" 2>&1 &observer=$!;observer_phase=phase1
(run_native phase1 "$METHOD1") &p1=$!
python3 "$OBS" wait-ready "$UDID" "$DIR" > "$DIR/phase1-ready-observer.log" 2>&1 &ready_host=$!
while kill -0 "$ready_host" 2>/dev/null;do
  if ! kill -0 "$p1" 2>/dev/null;then kill "$ready_host" 2>/dev/null || true;break;fi
  sleep 1
done
ready_ok=0;wait "$ready_host" || ready_ok=1;ready_host=""
if [ "$ready_ok" = 0 ] && kill -0 "$p1" 2>/dev/null;then
  # Only actual background readiness and independently matching same container,
  # app PID and latest durable bytes authorize this exact one termination.
  python3 "$OBS" terminate "$UDID" "$DIR" > "$DIR/terminate-observer.log" 2>&1 || ready_ok=1
else ready_ok=1;fi
wait "$p1" || ready_ok=1;p1=""
touch "$DIR/observer-stop-phase1";wait "$observer" || ready_ok=1;observer=""
[ "$ready_ok" = 0 ] && phase1_ok=1
if [ "$phase1_ok" = 1 ];then
  # Same exact guest, same app data container, fresh real app process. No
  # reset/reseed/uninstall. The next actual XCUI method launches the same app.
  python3 "$OBS" observe "$UDID" "$DIR" --phase phase2 > "$DIR/phase2-observer.log" 2>&1 &observer=$!;observer_phase=phase2
  phase2_status=0;run_native phase2 "$METHOD2" || phase2_status=1
  touch "$DIR/observer-stop-phase2";wait "$observer" || phase2_status=1;observer=""
  python3 "$OBS" after "$UDID" "$DIR" > "$DIR/after-observer.log" 2>&1 || phase2_status=1
  [ "$phase2_status" = 0 ] && phase2_ok=1
fi
status=0;[ "$phase1_ok" = 1 ] && [ "$phase2_ok" = 1 ] || status=1
xcrun simctl ui "$UDID" appearance > "$DIR/appearance-after.txt" || status=1
python3 tools/paper_draft_desk_code_proof.py "$DERIVED" "$EVIDENCE/build.log" > "$DIR/code-after.json" || status=1
xcrun simctl shutdown "$UDID" > "$DIR/shutdown.log" 2>&1 || true
xcrun simctl delete "$UDID" > "$DIR/delete.log" 2>&1 || status=1
xcrun simctl list devices --json | python3 -c 'import sys,json; u=sys.argv[1]; print(json.dumps([x for xs in json.load(sys.stdin)["devices"].values() for x in xs if x["udid"]==u]))' "$UDID" > "$DIR/guest-after.json" || status=1
python3 - "$DIR/guest-after.json" <<'PY' || status=1
import sys,json;assert json.load(open(sys.argv[1]))==[]
PY
printf '%s\n' "$status" > "$DIR/status.txt"
if [ "$status" = 0 ];then trap - EXIT;fi
exit "$status"
