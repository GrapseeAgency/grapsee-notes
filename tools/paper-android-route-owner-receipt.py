#!/usr/bin/env python3
"""Independent six-case actual route ownership partition. No canonical credit."""
from __future__ import annotations
import argparse
import importlib.util
import json
from pathlib import Path

SPEC=importlib.util.spec_from_file_location("paper_integrity_receipt",Path(__file__).with_name("paper-android-integrity-receipt.py"))
BASE=importlib.util.module_from_spec(SPEC);SPEC.loader.exec_module(BASE)
OWNER=BASE.OWNER
CASES={
    **{f"{t}-paper-folder-reader":(t,OWNER+"#testPaperFolderFavoritesAndReaderDestructiveOwners") for t in ("Light","Dark")},
    **{f"{t}-paper-search-collections":(t,OWNER+"#testPaperAllNotesSearchTagAndCollectionDeleteOwners") for t in ("Light","Dark")},
    **{f"{t}-legacy-reader":(t,OWNER+"#testLegacyReaderDestructiveOwners") for t in ("Light","Dark")},
}
PAGE="old actual page Delete action rejected with exact current route/request and notebook bytes"
FILE="old actual reader Remove action rejected with exact current route/file/request and notebook bytes"
FOLDER_OPENER="old actual Folder Delete opener could not replace the fresh real modal"
READER_OPENER="old actual reader Delete opener could not replace the fresh real modal"
REMOVE_OPENER="old actual reader Remove opener could not replace the fresh real same-file modal"
REMOVED="fresh actual reader Remove unlinked exact attachment once; original file bytes protected by actual history"
DELETED="fresh actual reader Delete moved only exact changed note to durable Bin and kept original attachment history"
FILTERED="actual retained Search confirm rejected after same-route scope excluded note; exact bytes preserved"
QUERY="actual changed Search query no longer allowed old result opener"
ALL_DELETED="fresh actual All Notes Delete moved only its exact note to real durable Bin"

def result_menu(label):
    return f"actual {label} result menu, canceled opener, same-owner fresh exact 48dp confirm/cancel proved"

def proof_sequence(label):
    theme=CASES[label][0]
    family="legacy" if label.endswith("-legacy-reader") else "paper"
    start=f"actual native route owner theme {theme} family {family}"
    reader=[PAGE,PAGE,PAGE,READER_OPENER,PAGE,PAGE]
    remover=[FILE,FILE,FILE,REMOVE_OPENER,FILE,FILE,FILE,FILE,REMOVED]
    if label.endswith("-paper-folder-reader"):
        folder=[PAGE,PAGE,PAGE,FOLDER_OPENER,PAGE,PAGE,PAGE,PAGE,PAGE]
        return [start,*folder,*reader,PAGE,PAGE,*remover,PAGE,PAGE,PAGE,PAGE,DELETED]
    if label.endswith("-legacy-reader"):
        return [start,*reader,*remover,PAGE,PAGE,DELETED]
    return [start,*([PAGE]*5),result_menu("All Notes"),*([PAGE]*6),result_menu("Search"),
            FILTERED,*([PAGE]*5),result_menu("Search restored current filter"),PAGE,QUERY,
            *([PAGE]*6),result_menu("Tag"),*([PAGE]*6),result_menu("Collection"),PAGE,PAGE,ALL_DELETED]

def stage_proof(directory,label,native_lines):
    stages=BASE.raw(directory/"native-stages.txt").splitlines()
    parsed=[BASE.STAGE.fullmatch(line) for line in stages]
    BASE.require(stages and all(parsed),"invalid actual route stage file")
    times=[int(x.group(1)) for x in parsed]
    BASE.require(times[0]>0 and times==sorted(times),"invalid actual monotonic route-stage time order")
    BASE.require(native_lines and all(t=="PaperDraftExitOwner" for t,_,_ in native_lines),"wrong actual route native tag")
    BASE.require(len({pid for _,pid,_ in native_lines})==1,"actual route native logs differ in process identity")
    BASE.require([m for _,_,m in native_lines]==stages,"actual route native file/logcat stage lines differ")
    expected=proof_sequence(label)
    known=set().union(*(set(proof_sequence(case)) for case in CASES))
    actual=[x.group(2) for x in parsed if x.group(2) in known]
    BASE.require(actual==expected,"actual exact current route milestones missing, duplicate, wrong theme or out of order")
    proof_times=[int(x.group(1)) for x in parsed if x.group(2) in known]
    # Adjacent real postassertion lines can share the same uptime ms.
    BASE.require(proof_times==sorted(proof_times) and proof_times[0]<proof_times[-1],"actual route proof time order incomplete")
    return {"process":native_lines[0][1],"stageCount":len(stages),"proofStages":actual,"proofUptimeMillis":proof_times}

def verify_case(directory,label):
    return BASE.verify_case(directory,label,cases=CASES,avd_prefix="paper-android-route-owner",stage_verifier=stage_proof)

def seal(root,revision):
    report=BASE.seal(root,revision,cases_expected=CASES,case_verifier=verify_case)
    report["partition"]="route-owner"
    return report

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--evidence",type=Path,required=True);parser.add_argument("--revision",required=True)
    args=parser.parse_args();report=seal(args.evidence,args.revision)
    (args.evidence/"receipt.json").write_text(json.dumps(report,indent=2,sort_keys=True)+"\n",encoding="utf-8")
    print(json.dumps({"revision":report["revision"],"partition":report["partition"],"gatePassed":report["gatePassed"],"errors":report["errors"]},indent=2))
    return 0 if report["gatePassed"] else 1

if __name__=="__main__":
    raise SystemExit(main())
