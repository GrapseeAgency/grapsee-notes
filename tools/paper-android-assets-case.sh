#!/usr/bin/env bash
# Six real noncanonical original-art journeys, each in a fresh runner-owned official API35 guest.
set -euo pipefail
: "${EVIDENCE:?}" "${ANDROID_HOME:?}" "${ANDROID_AVD_HOME:?}" "${JAVA_HOME_17_X64:?}"
export PATH="$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"
export JAVA_HOME="$JAVA_HOME_17_X64"
test -c /dev/kvm
if [ ! -r /dev/kvm ] || [ ! -w /dev/kvm ]; then sudo -n chmod a+rw /dev/kvm; fi
test -r /dev/kvm && test -w /dev/kvm
IMAGE="system-images;android-35;google_apis;x86_64"
IMAGE_DIR="$ANDROID_HOME/system-images/android-35/google_apis/x86_64"
mkdir -p "$EVIDENCE/raw" "$ANDROID_AVD_HOME"
if ! command -v emulator >/dev/null; then timeout 300 sdkmanager --install emulator </dev/null; fi
if [ ! -s "$IMAGE_DIR/source.properties" ]; then timeout 600 sdkmanager --install "$IMAGE" </dev/null; fi
test -s "$IMAGE_DIR/source.properties"
cp "$IMAGE_DIR/source.properties" "$EVIDENCE/image-source.properties"
# Existing hosted official QEMU may require libpulse0 even with -no-audio.
if ! timeout 20 emulator -version >"$EVIDENCE/emulator-version-before.txt" 2>&1; then
  grep -F 'libpulse.so.0: cannot open shared object file' "$EVIDENCE/emulator-version-before.txt" >/dev/null
  QEMU="$ANDROID_HOME/emulator/qemu/linux-x86_64/qemu-system-x86_64";test -x "$QEMU"
  ldd "$QEMU" >"$EVIDENCE/qemu-libraries-before.txt" 2>&1 || true
  grep -E 'libpulse[.]so[.]0[[:space:]]+=>[[:space:]]+not found' "$EVIDENCE/qemu-libraries-before.txt" >/dev/null
  timeout 150 sudo -n apt-get update >"$EVIDENCE/libpulse-package-index.txt" 2>&1
  timeout 90 sudo -n env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends libpulse0 >"$EVIDENCE/libpulse-install.txt" 2>&1
  ldd "$QEMU" >"$EVIDENCE/qemu-libraries-after.txt" 2>&1
  ! grep -E 'libpulse[.]so[.]0[[:space:]]+=>[[:space:]]+not found' "$EVIDENCE/qemu-libraries-after.txt" >/dev/null
  grep -E 'libpulse[.]so[.]0[[:space:]]+=>[[:space:]]+/' "$EVIDENCE/qemu-libraries-after.txt" >/dev/null
  dpkg-query -W -f='libpulse0=${Version}\n' libpulse0 >"$EVIDENCE/libpulse-version.txt"
  timeout 20 emulator -version >"$EVIDENCE/emulator-version.txt" 2>&1
else
  cp "$EVIDENCE/emulator-version-before.txt" "$EVIDENCE/emulator-version.txt"
fi
timeout 20 emulator -accel-check > "$EVIDENCE/emulator-acceleration.txt"
export ANDROID_SERIAL=emulator-5556
current_pid="";current_avd="";current_boot="";current_dir="";preflight_phase="";required_distinct_boot=""
stop_device() {
  if [ -n "$current_pid" ]; then
    local pid="$current_pid" avd="$current_avd" boot="$current_boot" dir="$current_dir"
    timeout 20 adb emu kill >/dev/null 2>&1 || kill "$pid" 2>/dev/null || true
    for _ in $(seq 1 60); do
      if ! kill -0 "$pid" 2>/dev/null; then break; fi
      sleep 1
    done
    if kill -0 "$pid" 2>/dev/null; then return 1; fi
    wait "$pid" || true
    local devices=""
    for _ in $(seq 1 30); do
      devices="$(timeout 8 adb devices -l | tr -d '\r')" || return 1
      if ! printf '%s\n' "$devices" | grep -Eq '^emulator-5556[[:space:]]'; then break; fi
      sleep 1
    done
    if printf '%s\n' "$devices" | grep -Eq '^emulator-5556[[:space:]]'; then return 1; fi
    printf '%s\n' "$devices" > "$dir/adb-devices-after-teardown.txt"
  fi
  if [ -n "$current_avd" ]; then
    [[ "$current_avd" == paper-android-assets-* ]] || return 1
    timeout 30 avdmanager delete avd --name "$current_avd" > "$current_dir/avd-delete.txt" 2>&1 || return 1
    [ ! -e "$ANDROID_AVD_HOME/$current_avd.avd" ] && [ ! -L "$ANDROID_AVD_HOME/$current_avd.avd" ] &&
      [ ! -e "$ANDROID_AVD_HOME/$current_avd.ini" ] && [ ! -L "$ANDROID_AVD_HOME/$current_avd.ini" ] || return 1
    if [ -n "$current_pid" ]; then
      # Seal teardown only after real PID/serial absence AND successful
      # deletion of this exact runner-owned AVD and its registration.
      printf 'avd=%s\npid=%s\nbootId=%s\nprocessExited=true\nserialAbsent=true\navdDeleteSucceeded=true\navdDirectoryAbsent=true\navdIniAbsent=true\n' "$current_avd" "$current_pid" "$current_boot" > "$current_dir/teardown.txt"
    fi
    current_pid="";current_avd=""
  fi
}
trap 'stop_device || true' EXIT
launcher_ready() {
  local label="$1" dir="$2" stable=0 actual="" deadline=$((SECONDS+100)) dump
  while [ "$SECONDS" -lt "$deadline" ]; do
    if dump="$(timeout 15 adb shell dumpsys window | tr -d '\r')"; then
      actual="$(printf '%s\n' "$dump" | grep -E '^[[:space:]]*mCurrentFocus=Window\{[^}]+\}$' || true)"
    else actual=""; fi
    printf '%s %s\n' "$label" "$actual" >> "$dir/launcher-focus.txt"
    if [[ "$actual" != *$'\n'* && "$actual" =~ ^[[:space:]]*mCurrentFocus=Window\{[^}]*[[:space:]]com\.google\.android\.apps\.nexuslauncher/[^}]+\}$ ]]; then
      stable=$((stable+1)); [ "$stable" -lt 3 ] || return 0
    else stable=0; fi
    sleep 2
  done
  return 1
}
readiness() {
  local d="$1" phase="$2" boot sdk actual_serial actual_name actual_size actual_density actual_font fingerprint night
  boot="$(timeout 8 adb shell getprop sys.boot_completed | tr -d '\r')" || return 1
  sdk="$(timeout 8 adb shell getprop ro.build.version.sdk | tr -d '\r')" || return 1
  actual_serial="$(timeout 8 adb get-serialno | tr -d '\r')" || return 1
  actual_name="$(timeout 15 adb emu avd name | tr -d '\r' | head -n 1)" || return 1
  local actual_boot
  actual_boot="$(timeout 8 adb shell cat /proc/sys/kernel/random/boot_id | tr -d '\r')" || return 1
  [ "$boot" = 1 ] && [ "$sdk" = 35 ] && [ "$actual_serial" = "$ANDROID_SERIAL" ] && [ "$actual_name" = "$current_avd" ] && [ "$actual_boot" = "$current_boot" ] || return 1
  actual_size="$(timeout 10 adb shell wm size | tr -d '\r' | tail -n 1)" || return 1
  actual_density="$(timeout 10 adb shell wm density | tr -d '\r' | tail -n 1)" || return 1
  actual_font="$(timeout 10 adb shell settings get system font_scale | tr -d '\r')" || return 1
  fingerprint="$(timeout 10 adb shell getprop ro.build.fingerprint | tr -d '\r')" || return 1
  night="$(timeout 15 adb shell cmd uimode night | tr -d '\r')" || return 1
  [[ "$actual_size" == "Override size: 891x1980" || "$actual_size" == "Physical size: 891x1980" ]] || return 1
  [[ "$actual_density" == "Override density: 360" || "$actual_density" == "Physical density: 360" ]] || return 1
  [ "$actual_font" = 1.0 ] || return 1
  [[ "$fingerprint" == *sdk_gphone* || "$fingerprint" == *generic* ]] || return 1
  printf 'avd=%s\nserial=%s\npid=%s\nbootId=%s\nsdk=%s\nboot=%s\nsize=%s\ndensity=%s\nfont=%s\nfingerprint=%s\nnight=%s\n' "$actual_name" "$actual_serial" "$current_pid" "$actual_boot" "$sdk" "$boot" "$actual_size" "$actual_density" "$actual_font" "$fingerprint" "$night" > "$d/$phase.txt"
}
prepare_device() {
  local label="$1" theme="$2" d="$3" avd="paper-android-assets-$1" deadline
  stop_device || return 1
  current_dir="$d";current_boot="";preflight_phase="boot"
  # This exact serial must not already be occupied; never terminate an unrelated guest.
  timeout 8 adb devices -l > "$d/adb-devices-before.txt" || return 1
  if grep -Eq '^emulator-5556[[:space:]]' "$d/adb-devices-before.txt"; then return 1; fi
  printf 'no\n' | timeout 60 avdmanager create avd --name "$avd" --package "$IMAGE" --device pixel_7 || return 1
  current_avd="$avd"
  emulator -avd "$avd" -port 5556 -wipe-data -no-window -no-audio -no-boot-anim -gpu swiftshader_indirect -no-snapshot -accel on > "$d/emulator.log" 2>&1 &
  current_pid=$!
  timeout 90 adb wait-for-device || return 1
  deadline=$((SECONDS+180))
  while [ "$SECONDS" -lt "$deadline" ]; do
    [ "$(timeout 8 adb shell getprop sys.boot_completed | tr -d '\r' || true)" = 1 ] && break
    sleep 1
  done
  [ "$(timeout 8 adb shell getprop sys.boot_completed | tr -d '\r')" = 1 ] || return 1
  current_boot="$(timeout 8 adb shell cat /proc/sys/kernel/random/boot_id | tr -d '\r')" || return 1
  [[ "$current_boot" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] || return 1
  [ -z "$required_distinct_boot" ] || [ "$current_boot" != "$required_distinct_boot" ] || return 1
  local actual_serial actual_name actual_sdk
  actual_serial="$(timeout 8 adb get-serialno | tr -d '\r')" || return 1
  actual_name="$(timeout 15 adb emu avd name | tr -d '\r' | head -n 1)" || return 1
  actual_sdk="$(timeout 8 adb shell getprop ro.build.version.sdk | tr -d '\r')" || return 1
  [ "$actual_serial" = "$ANDROID_SERIAL" ] && [ "$actual_name" = "$avd" ] && [ "$actual_sdk" = 35 ] || return 1
  printf 'avd=%s\nserial=%s\npid=%s\nbootId=%s\nsdk=%s\nboot=1\n' "$actual_name" "$actual_serial" "$current_pid" "$current_boot" "$actual_sdk" > "$d/boot-identity.txt"
  timeout 15 adb shell input keyevent 82 || return 1
  preflight_phase="launcher-before-viewport"
  launcher_ready before-viewport "$d" || return 1
  preflight_phase="viewport-install"
  timeout 15 adb shell wm size 891x1980 || return 1
  timeout 15 adb shell wm density 360 || return 1
  timeout 15 adb shell settings put system font_scale 1.0 || return 1
  timeout 15 adb shell settings put system accelerometer_rotation 0 || return 1
  timeout 15 adb shell settings put system user_rotation 0 || return 1
  if [ "$theme" = Dark ]; then timeout 15 adb shell cmd uimode night yes || return 1
  else timeout 15 adb shell cmd uimode night no || return 1; fi
  # A fresh official guest must contain neither APK before installing.
  timeout 15 adb shell pm list packages com.grapsee.notes > "$d/preinstall-packages.txt" || return 1
  [ -z "$(tr -d '\r\n' < "$d/preinstall-packages.txt")" ] || return 1
  timeout 120 adb install android/app/build/outputs/apk/debug/app-debug.apk > "$d/install-app.txt" || return 1
  timeout 120 adb install android/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk > "$d/install-test.txt" || return 1
  timeout 15 adb shell pm path com.grapsee.notes > "$d/app-path.txt" || return 1
  timeout 15 adb shell pm path com.grapsee.notes.test > "$d/test-path.txt" || return 1
  launcher_ready after-install "$d" || return 1
  readiness "$d" preflight || return 1
  preflight_phase="ready"
  if [ -n "$required_distinct_boot" ]; then printf '2\n'; else printf '1\n'; fi > "$d/preflight-attempt.txt"
}
retry_proven_launcher_anr() {
  local label="$1" d="$2" old_boot="$current_boot" old_pid="$current_pid" avd="paper-android-assets-$1" focus first="$2/retry-first"
  # Only a proven external Launcher ANR before any viewport/APK/test work.
  # Never dismiss the OS dialog or retry actual app, observer or native actions.
  [ "$preflight_phase" = launcher-before-viewport ] && [ -z "$required_distinct_boot" ] &&
    [ "$current_avd" = "$avd" ] && [ "$ANDROID_SERIAL" = emulator-5556 ] && [ -n "$old_pid" ] &&
    [ -f "$d/boot-identity.txt" ] && [ -f "$d/launcher-focus.txt" ] &&
    [ ! -e "$first" ] && [ ! -e "$d/preinstall-packages.txt" ] && [ ! -e "$d/install-app.txt" ] &&
    [ ! -e "$d/install-test.txt" ] && [ ! -e "$d/preflight.txt" ] && [ ! -e "$d/instrument-request.txt" ] && [ ! -e "$d/test.log" ] || return 1
  timeout 20 adb shell dumpsys window > "$d/retry-window.txt" || return 1
  timeout 20 adb shell dumpsys activity lastanr > "$d/retry-last-anr.txt" || return 1
  focus="$(tr -d '\r' < "$d/retry-window.txt" | grep -E '^[[:space:]]*mCurrentFocus=Window\{[^}]+\}$' || true)"
  [[ "$focus" != *$'\n'* && "$focus" =~ ^[[:space:]]*mCurrentFocus=Window\{[^}]*[[:space:]]Application[[:space:]]Not[[:space:]]Responding:[[:space:]]com\.google\.android\.apps\.nexuslauncher\}$ ]] || return 1
  [ "$(tail -n 3 "$d/launcher-focus.txt" | grep -Fc 'Application Not Responding: com.google.android.apps.nexuslauncher}')" = 3 ] || return 1
  ! grep -qv '^before-viewport ' "$d/launcher-focus.txt" || return 1
  grep -Fq 'Reason: Input dispatching timed out (Application does not have a focused window).' "$d/retry-last-anr.txt" || return 1
  grep -Eq 'topResumedActivity=ActivityRecord\{[^}]*com[.]google[.]android[.]apps[.]nexuslauncher/[.]NexusLauncherActivity' "$d/retry-last-anr.txt" || return 1
  grep -Eq 'Application at fault: ActivityRecord\{[^}]*com[.]google[.]android[.]apps[.]nexuslauncher/[.]NexusLauncherActivity' "$d/retry-window.txt" || return 1
  [ "$(timeout 8 adb shell cat /proc/sys/kernel/random/boot_id | tr -d '\r')" = "$old_boot" ] || return 1
  timeout 15 adb shell pm list packages --user 0 | tr -d '\r' > "$d/retry-packages.txt" || return 1
  grep -Fxq 'package:com.google.android.apps.nexuslauncher' "$d/retry-packages.txt" || return 1
  ! grep -Eq '^package:com[.]grapsee[.]notes([.]test)?$' "$d/retry-packages.txt" || return 1
  [ "$(timeout 8 adb shell cat /proc/sys/kernel/random/boot_id | tr -d '\r')" = "$old_boot" ] || return 1
  # Preserve original files and actual strict stop_device proof under a
  # dedicated first-attempt directory, before starting another guest.
  stop_device || return 1
  [ -z "$current_pid" ] && [ -z "$current_avd" ] && [ -f "$d/teardown.txt" ] &&
    ! kill -0 "$old_pid" 2>/dev/null && [ ! -e "$ANDROID_AVD_HOME/$avd.avd" ] && [ ! -L "$ANDROID_AVD_HOME/$avd.avd" ] &&
    [ ! -e "$ANDROID_AVD_HOME/$avd.ini" ] && [ ! -L "$ANDROID_AVD_HOME/$avd.ini" ] || return 1
  mkdir "$first" || return 1
  for name in adb-devices-before.txt emulator.log boot-identity.txt launcher-focus.txt retry-window.txt retry-last-anr.txt retry-packages.txt adb-devices-after-teardown.txt avd-delete.txt teardown.txt; do
    mv "$d/$name" "$first/$name" || return 1
  done
  required_distinct_boot="$old_boot"
}
run_case() {
  local label="$1" theme="$2" method="$3" d="$EVIDENCE/raw/$1" status=0 prep=0 native_log_status=1
  local prepared=0
  mkdir -p "$d";required_distinct_boot=""
  if prepare_device "$label" "$theme" "$d";then prepared=1
  elif retry_proven_launcher_anr "$label" "$d";then
    if prepare_device "$label" "$theme" "$d";then prepared=1;fi
  fi
  if [ "$prepared" = 1 ]; then
    # Only exact fresh DEBUG package private notes path, read-only. Observe
    # genuine initial absence and final actual committed notebook on same guest.
    timeout 15 adb shell run-as com.grapsee.notes test ! -e files/notes-v1.json > "$d/native-private-before.txt" 2>&1 || prep=1
    printf '%s\n' "$prep" > "$d/native-private-before-status.txt"
    if [ "$prep" = 0 ]; then
      printf 'method=%s\ntheme=%s\n' "$method" "$theme" > "$d/instrument-request.txt"
      timeout 1200 adb shell am instrument -w -e class "$method" -e paperDisposableAvd true -e paperTheme "$theme" com.grapsee.notes.test/androidx.test.runner.AndroidJUnitRunner > "$d/test.log" 2>&1 || status=$?
      # Preserve the real instrumentation transport status; a successful
      # transport can still carry an actual XCTest/JUnit native failure.
      printf '%s\n' "$status" > "$d/instrument-status.txt"
      if [ "$status" = 0 ] && [ "$(grep -Ec '^OK \(1 test\)[[:space:]]*$' "$d/test.log" || true)" = 1 ] &&
        ! grep -Eq 'FAILURES!!!|INSTRUMENTATION_FAILED|INSTRUMENTATION_ABORTED|Tests run:' "$d/test.log" &&
        grep -Eq '^com[.]grapsee[.]notes[.]PaperBatchCJourneyTest:[.][[:space:]]*$' "$d/test.log"; then native_log_status=0; fi
      timeout 45 adb pull /sdcard/Android/data/com.grapsee.notes/files/paper-batch-c/. "$d/" > "$d/pull-native.txt" 2>&1 || prep=1
      timeout 25 adb logcat -d -b main -v brief -s PaperAssetNative:I '*:S' > "$d/native-logcat.txt" 2>&1 || prep=1
      timeout 20 adb shell run-as com.grapsee.notes test -f files/notes-v1.json || prep=1
      timeout 20 adb shell run-as com.grapsee.notes test ! -L files/notes-v1.json || prep=1
      timeout 30 adb exec-out run-as com.grapsee.notes cat files/notes-v1.json > "$d/host-final-notebook.json" || prep=1
      if [[ "$label" == *-pack ]]; then
        # Diagnostic-only fixed phase/reason trace from the exact same guest,
        # separate from the actual success-proof PaperAssetNative stream.
        timeout 25 adb logcat -d -b main -v brief -s PaperAssetPackDebug:I '*:S' > "$d/asset-pack-debug-logcat.txt" 2>&1 || prep=1
        local absent=0
        timeout 20 adb shell run-as com.grapsee.notes test ! -e files/paper-asset-packs/pack-qa-coastal-two-001 > "$d/host-pack-absent.txt" 2>&1 || absent=$?
        printf '%s\n' "$absent" > "$d/host-pack-absent-status.txt"
        [ "$absent" = 0 ] || prep=1
      fi
      readiness "$d" postflight || prep=1
    fi
  else prep=1;fi
  printf '%s\n' "$native_log_status" > "$d/native-log-status.txt"
  if [ "$status" != 0 ] || [ "$prep" != 0 ] || [ "$native_log_status" != 0 ]; then
    timeout 15 adb shell dumpsys window > "$d/failure-windows.txt" 2>&1 || true
    timeout 15 adb exec-out screencap -p > "$d/failure-screen.png" 2>/dev/null || true
  fi
  stop_device || return 1
  printf '%s\n' "$prep" > "$d/runner-status.txt"
  [ "$status" = 0 ] && [ "$prep" = 0 ] && [ "$native_log_status" = 0 ]
}
failed=0
case "${PAPER_ASSET_APPEARANCE_ONLY:-false}" in true|false) ;; *) exit 2;;esac
for theme in Light Dark; do
  if [ "${PAPER_ASSET_APPEARANCE_ONLY:-false}" != true ];then
    run_case "$theme-sticker" "$theme" 'com.grapsee.notes.PaperBatchCJourneyTest#testActualOrdinaryNoteStickerRoundtripAndExport' || failed=1
    run_case "$theme-pack" "$theme" 'com.grapsee.notes.PaperBatchCJourneyTest#testActualAssetPackPortableArtworkJourney' || failed=1
  fi
  run_case "$theme-appearance" "$theme" 'com.grapsee.notes.PaperBatchCJourneyTest#testActualFolderArtIconAndNoteCoverJourney' || failed=1
done
exit "$failed"
