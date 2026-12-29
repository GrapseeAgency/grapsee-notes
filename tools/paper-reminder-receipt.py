#!/usr/bin/env python3
"""Seal disposable native local reminder evidence; no inference from elapsed time."""
import argparse,hashlib,json,pathlib,sys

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
        check(root,"before-reboot",[prefix+"permission-reboot-allow.txt",prefix+"alarm-before-device-reboot.txt",prefix+"reboot-identity.txt"]),
        check(root,"after-reboot",[prefix+"alarm-after-device-reboot.txt",prefix+"alarm-absent-reboot-cancel.txt",prefix+"reboot-proof.txt"]),
        check(root,"observed-delivery",[prefix+"permission-delivery-allow.txt",prefix+"alarm-delivery-scheduled.txt",prefix+"actual-system-delivered.png",prefix+"delivery-real-proof.txt"])
    ]
    receipt=dict(schema=1,task="paper-local-reminders",platform=a.platform,commit=a.commit,run=a.run,
                 kind="native-emulator",disposableOnly=True,buildProofSHA256=sha(build) if build.is_file() else None,
                 os=device.read_text().strip() if device.is_file() else None,cases=cases,
                 scheduledCancelRebootGate=build_ok and all(x["passed"] for x in cases[:3]),
                 observedDeliveryGate=build_ok and cases[3]["passed"],
                 nativeFunctionalGate=build_ok and all(x["passed"] for x in cases),
                 note="Real Android local alarm is inexact; delivery not proven unless actual system notification and exact identity observed.")
    with (root/"receipt.json").open("x") as f:json.dump(receipt,f,indent=2)
    print(json.dumps(receipt,indent=2))
    return 0 if receipt["nativeFunctionalGate"] else 1

if __name__=="__main__":sys.exit(main())
