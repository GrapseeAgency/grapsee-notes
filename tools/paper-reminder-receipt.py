#!/usr/bin/env python3
"""Seal disposable native local reminder evidence; no inference from elapsed time."""
import argparse,hashlib,json,pathlib,sys
from paper_reminder_host_reboot import verify_reboot_receipts, RAW_FILES

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def check(root,case,required):
    d=root/"raw"/case
    log=d/"test.log";status=d/"status.txt"
    files=[]
    for name in required:
        p=d/name
        if not p.is_file() or p.stat().st_size==0:
            files.append(dict(name=name,present=False))
        else:
            files.append(dict(name=name,present=True,sha256=sha(p),bytes=p.stat().st_size))
    passed=(status.is_file() and status.read_text().strip()=="0" and log.is_file()
            and "OK (1 test)" in log.read_text(errors="replace") and all(x["present"] for x in files))
    result=dict(case=case,passed=passed,requiredNativeProof=files,
                logSHA256=sha(log) if log.is_file() else None)
    if case=="observed-delivery":
        # Explicit bounded native wait failure is NOT VERIFIED, not a
        # successful synthetic alarm or a guaranteed-delivery claim.
        result["delivery"]="OBSERVED" if passed else "NOT VERIFIED"
    return result

def fresh_delivery_device(path):
    if not path.is_file():return False
    lines=path.read_text().splitlines()
    fields=dict(line.split("=",1) for line in lines if "=" in line)
    expected=dict(old_avd="paper-reminder-evidence",old_serial="emulator-5556",old_process_stopped="true",
                  delivery_avd="paper-reminder-delivery-evidence",delivery_serial="emulator-5558",boot_completed="1",sdk="35")
    return (all(fields.get(k)==v for k,v in expected.items()) and
            fields.get("size") in ("Override size: 891x1980","Physical size: 891x1980") and
            fields.get("density") in ("Override density: 360","Physical density: 360") and
            bool(fields.get("fingerprint")) and ("sdk_gphone" in fields["fingerprint"] or "generic" in fields["fingerprint"]) and
            any(line.startswith("package:") and "/com.grapsee.notes-" in line for line in lines) and
            any(line.startswith("package:") and "/com.grapsee.notes.test-" in line for line in lines))

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("root",type=pathlib.Path);p.add_argument("--platform",choices=("android",),required=True)
    p.add_argument("--commit",required=True);p.add_argument("--run",required=True)
    a=p.parse_args();root=a.root;root.mkdir(parents=True,exist_ok=True)
    build=root/"build-proof.txt";device=root/"device-os.txt"
    build_ok=build.is_file() and ("sha="+a.commit) in build.read_text() and device.is_file()
    prefix="diagnostic-reminder-"
    cases=[
        check(root,"deny-retry-cancel",[prefix+x+".txt" for x in ("permission-deny","permission-retry-allow",
            "alarm-absent-before-explicit-confirm","alarm-absent-unsaved-staged","alarm-absent-denied-saved",
            "alarm-retry-scheduled","alarm-discard-preserves-other-saved-alarm","alarm-absent-after-real-cancel",
            "alarm-before-real-delete","alarm-absent-after-real-note-delete","denied-retry-cancel-proof")]),
        check(root,"before-reboot",[prefix+"permission-reboot-allow.txt",prefix+"alarm-before-device-reboot.txt",prefix+"reboot-identity.txt",
            "diagnostic-host-preboot-verified.json"]+[f"diagnostic-host-{phase}-{kind}.txt" for phase in ("preboot-initial","preboot") for kind in RAW_FILES]),
        check(root,"after-reboot",[prefix+"alarm-after-foreground-reconcile.txt",prefix+"alarm-absent-reboot-cancel.txt",prefix+"reboot-proof.txt",
            "diagnostic-host-postboot-verified.json"]+[f"diagnostic-host-postboot-{kind}.txt" for kind in RAW_FILES]),
        check(root,"observed-delivery",[prefix+"permission-delivery-allow.txt",prefix+"alarm-delivery-scheduled.txt",prefix+"actual-system-delivered.png",prefix+"delivery-real-proof.txt",prefix+"delivery-actual-lifecycle-teardown.txt","diagnostic-delivery-fresh-device.txt"])
    ]
    # Independently re-parse the exact host observations. The native test
    # cannot award a boot receipt after instrumentation has already started.
    host_reboot_ok=False
    try:
        host_proof=verify_reboot_receipts(root/"raw"/"before-reboot",root/"raw"/"after-reboot")
        cases[2]["actualHostRebootProof"]=host_proof
        host_reboot_ok=True
        if host_proof["initialPackageStopped"]:
            launch=root/"raw"/"before-reboot"/"diagnostic-host-preboot-user-launch.txt"
            cases[1]["requiredNativeProof"].append(dict(name=launch.name,present=True,sha256=sha(launch),bytes=launch.stat().st_size))
    except (OSError,ValueError,KeyError,TypeError) as e:
        cases[2]["actualHostRebootFailure"]=str(e)
        cases[2]["passed"]=False
    # A second actual device is mandatory for this deliberately isolated
    # delivery trial. Do not award delivery credit from an old/shared AVD.
    fresh_ok=fresh_delivery_device(root/"raw"/"observed-delivery"/"diagnostic-delivery-fresh-device.txt")
    cases[3]["freshDeviceVerified"]=fresh_ok
    # Real notification delivery can update the Activity's Intent. The
    # framework's original-launcher observer may miss its actual destruction;
    # require the independent same-instance AndroidX lifecycle event, actual
    # destroyed and unfocused Activity, and exact original Intent mismatch.
    teardown=root/"raw"/"observed-delivery"/(prefix+"delivery-actual-lifecycle-teardown.txt")
    start="actual same-instance AndroidX lifecycle DESTROYED=true; actual Activity isDestroyed=true; actual Activity hasWindowFocus=false; exact notification intent mismatch=true; standard ActivityScenario.close result="
    lifecycle_ok=teardown.is_file() and any(line in (start+"normal",start+"known AndroidX launcher/notification intent mismatch timeout, independently actual destroyed") for line in teardown.read_text().splitlines())
    cases[3]["actualLifecycleTeardownVerified"]=lifecycle_ok
    if not fresh_ok or not lifecycle_ok:
        cases[3]["passed"]=False
        cases[3]["delivery"]="NOT VERIFIED"
    receipt=dict(schema=1,task="paper-local-reminders",platform=a.platform,commit=a.commit,run=a.run,
                 kind="native-emulator",disposableOnly=True,buildProofSHA256=sha(build) if build.is_file() else None,
                 os=device.read_text().strip() if device.is_file() else None,cases=cases,
                 scheduledCancelRebootGate=build_ok and host_reboot_ok and all(x["passed"] for x in cases[:3]),
                 observedDeliveryGate=build_ok and cases[3]["passed"],
                 nativeFunctionalGate=build_ok and all(x["passed"] for x in cases),
                 note="Real Android local alarm is inexact; delivery not proven unless actual system notification and exact identity observed.")
    with (root/"receipt.json").open("x") as f:json.dump(receipt,f,indent=2)
    print(json.dumps(receipt,indent=2))
    return 0 if receipt["nativeFunctionalGate"] else 1

if __name__=="__main__":sys.exit(main())
