#!/usr/bin/env python3
"""Independent local notebook file export proof, no canonical screenshot credit."""
import argparse,hashlib,json,pathlib,re,sys
from paper_d_offline_smoke_receipt import verify_offline_journey
p=argparse.ArgumentParser()
p.add_argument("root",type=pathlib.Path);p.add_argument("--commit",required=True);p.add_argument("--run",required=True)
a=p.parse_args();root=a.root
def sha(f):return hashlib.sha256(f.read_bytes()).hexdigest()
build=root/"build-proof.txt"
build_ok=build.is_file() and ("sha="+a.commit) in build.read_text().splitlines()
results=[]
for theme in ["Light","Dark"]:
    d=root/"raw"/theme; row={"theme":theme,"passed":False}
    try:
        log=d/"test.log";assert (d/"status.txt").read_text().strip()=="0"
        text=log.read_text(errors="replace")
        assert re.search(r"^OK \(1 test\)",text,re.M) and not re.search(r"FAILURES!!!|INSTRUMENTATION_FAILED|shortMsg=",text)
        expected=d/"diagnostic-export-notebook-before.json";actual=d/"diagnostic-export-actual.json";manifest=d/"diagnostic-export-integrity.json"
        e=expected.read_bytes();original=json.loads(e);m=json.loads(manifest.read_text())
        assert e and actual.read_bytes()==e
        assert m["expectedSHA256"]==m["actualSHA256"]==sha(expected)==sha(actual) and m["bytes"]==len(e)
        assert m["explicitCancel"] is True and m["actualVerified"] is True
        assert re.fullmatch(r"Grapsee-notebook-qa-[0-9a-f-]{36}\.json",m["nativeDestination"])
        assert m["privateBefore"]==m["privateAfterCancel"]==m["privateAfterSave"]
        assert m["privateBefore"]["files/notes-v1.json"]==sha(expected)
        assert any(k.startswith("files/editor-media/") for k in m["privateBefore"])
        assert "preferences/grapsee.appearance" in m["privateBefore"] and "preferences/paper-profile" in m["privateBefore"]
        assert len(original["notes"])==30 and len(original["deletedNotes"])==4 and len(original["revisions"])==4
        assert all(k not in original for k in ("reminders","templates","drafts","preferences"))
        # Native window/permission/chooser proof is not canonically rendered
        # app artwork. Preserve actual original system/result images.
        images=[d/f"diagnostic-{n}.png" for n in ("native-cancel-picker","native-cancel-return","native-save-picker","native-exact-filename","native-verified-save")]
        assert all(f.is_file() and f.read_bytes().startswith(b"\x89PNG\r\n\x1a\n") for f in images)
        row.update(passed=True,actualDocumentSHA256=sha(actual),actualBytes=len(e),testLogSHA256=sha(log),integritySHA256=sha(manifest),diagnostics={f.name:sha(f) for f in images})
    except (OSError,AssertionError,KeyError,TypeError,ValueError) as exc:row["reason"]=repr(exc)
    results.append(row)
# Keep the original two theme gates unchanged; the independent chain adds
# no canonical screen credit and must itself pass the actual offline proof.
offline_smoke={"case":"offline-smoke","theme":"Light","passed":False,"canonicalReferenceCredit":False}
try:
    offline_smoke=verify_offline_journey(root/"raw"/"offline-smoke")
except (OSError,AssertionError,KeyError,TypeError,ValueError,UnicodeError) as exc:
    offline_smoke["reason"]=repr(exc)
gate=build_ok and len(results)==2 and all(row["passed"] for row in results) and offline_smoke["passed"]
receipt={"schema":1,"task":"paper-d-local-notebook-export","platform":"android","commit":a.commit,"run":a.run,"disposableOnly":True,"buildProofSHA256":sha(build) if build.is_file() else None,"results":results,"offlineSmoke":offline_smoke,"nativeFunctionalGate":gate,"canonicalReferenceCredit":False,"scope":"Explicitly selected local saved notebook JSON, exact verified bytes; separate attachment/drawing files, drafts, reminders, templates and preferences excluded. No upload; not a full restorable backup."}
(root/"receipt.json").write_text(json.dumps(receipt,indent=2))
print(json.dumps(receipt,indent=2));sys.exit(0 if gate else 1)
