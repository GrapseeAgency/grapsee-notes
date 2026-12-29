#!/usr/bin/env python3
"""Seal complete D iPhone scope only from all four genuine independent partitions."""
import argparse,hashlib,json,pathlib,shutil,sys
p=argparse.ArgumentParser();p.add_argument("input",type=pathlib.Path);p.add_argument("output",type=pathlib.Path);p.add_argument("--registry",type=pathlib.Path,required=True);p.add_argument("--commit",required=True);p.add_argument("--run",required=True)
a=p.parse_args()
a.output.mkdir(parents=True,exist_ok=False)
def sha(f):return hashlib.sha256(f.read_bytes()).hexdigest()
registry=json.loads(a.registry.read_text())
groups={"management":({"management","history"},False),"settings":({"settings","create"},False),"reminder":({"reminder"},True),"origin":({"origin"},False)}
all_cases=registry["nativeJourneys"]["D"]
expected={(theme,s):(j["case"],theme) for theme in ("Light","Dark") for j in all_cases for s in j["screens"]}
rows={};journeys={};details={};errors=[]
for g,(cases,compact) in groups.items():
    found=[f for f in a.input.rglob("receipt.json") if json.loads(f.read_text()).get("group")==g]
    if len(found)!=1:errors.append(g+": exact partition receipt missing/duplicate");continue
    f=found[0];r=json.loads(f.read_text());root=f.parent
    try:
        assert r["commit"]==a.commit and r["run"]==a.run and r["platform"]=="iphone" and r["scope"]=="D"
        assert r["registrySHA256"]==sha(a.registry) and set(r["groupCases"])==cases and r["groupIncludesCompact"]==compact
        assert not r["nativeFunctionalGate"] and not r["evidenceComplete"],"Group must not pretend full scope"
        assert r["buildProofSHA256"]==sha(root/"build-proof.txt") and ("sha="+a.commit) in (root/"build-proof.txt").read_text()
        expected_rows={(theme,id) for theme in ("Light","Dark") for j in all_cases if j["case"] in cases for id in j["screens"]}
        assert len(r["rows"])==len(expected_rows) and {(x["theme"],x["screen"]) for x in r["rows"]}==expected_rows
        details[g]={"receiptSHA256":sha(f),"buildProofSHA256":r["buildProofSHA256"],"groupEvidenceComplete":r["groupEvidenceComplete"],"groupFunctionalGate":r["groupFunctionalGate"]}
        for row in r["rows"]:
            key=(row["theme"],row["screen"]);assert key not in rows
            # Never retain a claimed capture without validating original bytes.
            if row["status"]=="CAPTURED":
                for akey,hkey in (("capture","sha256"),("hierarchy","hierarchySHA256")):
                    rel=pathlib.Path(row[akey]);path=(root/rel).resolve()
                    assert path.is_relative_to(root.resolve()) and path.is_file() and not path.is_symlink() and sha(path)==row[hkey]
                    dest=a.output/rel;dest.parent.mkdir(parents=True,exist_ok=True);assert not dest.exists()
                    shutil.copyfile(path,dest);assert sha(dest)==row[hkey]
            rows[key]=dict(row,group=g)
        expected_journeys={(theme,j) for theme in ("Light","Dark") for j in cases}
        if compact:expected_journeys.add((None,"compact"))
        assert {(j.get("theme"),j["case"]) for j in r["journeys"]}==expected_journeys
        for j in r["journeys"]:
            key=(j.get("theme"),j["case"]);assert key not in journeys
            raw=root/"raw"/(j["case"] if j["case"]=="compact" else key[0]+"-"+j["case"])
            if j["passed"]:
                assert sha(raw/"test.log")==j["testLogSHA256"] and "** TEST SUCCEEDED **" in (raw/"test.log").read_text(errors="replace")
                assert (raw/"status.txt").read_text().strip()=="0"
                assert any(sha(p)==j["proofSHA256"] for p in raw.glob("diagnostic-*.txt"))
                assert "durableNativeProof" in j
                import importlib.util
                spec=importlib.util.spec_from_file_location("paper_d_native_proof",pathlib.Path(__file__).with_name("paper-d-native-proof.py"))
                module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
                assert module.same_receipt_result(module.verify(raw,"iphone",j["case"]),j["durableNativeProof"])
            journeys[key]=dict(j,group=g)
    except (AssertionError,KeyError,OSError,TypeError,ValueError) as e:errors.append(g+": "+repr(e))
for key,(case,theme) in expected.items():
    if key not in rows:rows[key]={"theme":key[0],"screen":key[1],"case":case,"status":"MISSING","journeyPassed":False}
expected_journey={(theme,j["case"]) for theme in ("Light","Dark") for j in all_cases}|{(None,"compact")}
for key in expected_journey:
    if key not in journeys:journeys[key]={"theme":key[0],"case":key[1],"passed":False}
valid=[r for r in rows.values() if r["status"]=="CAPTURED"]
unique=len({r["sha256"] for r in valid})==len(expected)
evidence=(not errors and len(details)==len(groups) and len(valid)==len(expected) and unique and all(r["journeyPassed"] for r in valid))
functional=evidence and all(j["passed"] for j in journeys.values()) and all(v["groupFunctionalGate"] for v in details.values())
receipt={"schema":1,"task":"paper-native-batch","scope":"D","baseline":"0f8d87d446d63b9dc667a1a6edf11a5a48e9c28a","registrySHA256":sha(a.registry),"commit":a.commit,"run":a.run,"platform":"iphone","device":"Native iPhone 16 simulator; independent compact iPhone SE3","os":"See exact member receipts/runtime.txt","kind":"native-simulator","captureMethod":"XCUIScreen.main.screenshot","expectedFrames":len(expected),"actualCaptureCount":len(valid),"rows":list(rows.values()),"journeys":list(journeys.values()),"partitions":details,"errors":errors,"evidenceComplete":evidence,"nativeFunctionalGate":functional,"visualFidelity":"NOT EVALUATED; actual raw comparison independent"}
with (a.output/"receipt.json").open("x") as f:json.dump(receipt,f,indent=2)
print(json.dumps(receipt,indent=2));sys.exit(0 if functional else 1)
