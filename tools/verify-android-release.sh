#!/usr/bin/env bash
# Run on a dedicated API 28 test emulator after installing the release APK.
# ART can reject a Compose method even when Gradle and all JVM tests pass.
set -euo pipefail
serial=${1:?Pass the Android 9 emulator serial, e.g. emulator-5554}
device=(adb -s "$serial" shell)
[[ $("${device[@]}" getprop ro.kernel.qemu) == 1 && $("${device[@]}" getprop ro.build.version.sdk) == 28 ]] || {
    echo "Requires an Android 9 emulator" >&2
    exit 2
}
apk=$("${device[@]}" pm path com.grapsee.notes)
[[ $apk == package:*/base.apk ]] || { echo "Install the release APK first" >&2; exit 2; }
work=$("${device[@]}" mktemp -d /data/local/tmp/grapsee-verify.XXXXXX)
[[ $work == /data/local/tmp/grapsee-verify.?????? ]] || exit 2
trap '"${device[@]}" rm -f "$work/check.odex" "$work/check.vdex"; "${device[@]}" rmdir "$work"' EXIT
"${device[@]}" dex2oat --dex-file="${apk#package:}" --oat-file="$work/check.odex" \
    --compiler-filter=verify --abort-on-hard-verifier-error || {
    echo "ART verification failed. Inspect adb -s $serial logcat -d -s dex2oat" >&2
    exit 1
}
echo "ART verified the installed Grapsee Notes APK."
