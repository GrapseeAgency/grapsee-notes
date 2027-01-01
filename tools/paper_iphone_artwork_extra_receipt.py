#!/usr/bin/env python3
"""Independent native supplemental receipt helpers; no canonical credit.

The existing first-scope artwork verifier remains unmodified. The separate
explicit supplemental runner must supply the same actual build/guest/result
evidence plus the separately scoped read-only observer and original XCUI
attachments. This file cannot substitute for an actual Xcode execution.
"""
from __future__ import annotations
import argparse,hashlib,json,re
from pathlib import Path
from paper_iphone_assets_receipt import (NOTE,OWNER,FOLDER,COVER,capture,cover_bytes,committed_art,
    fixture_book,keyed,original_note_unchanged,originals_unchanged,prove_process,verify_result,has,verify_source,verify_iphone_build,TOOL)
from paper_draft_desk_receipt import require,bytes_file,obj,raw,fields,HEX,same_id,digest,actual_notes,attachment
from paper_d_offline_smoke_receipt import strict_json

TITLE="Catalogue research Cafe\u0301 বসন্ত"
METHODS={"new-folder":"testActualPaperNewFolderCatalogueCancelCreateAndReopen",
         "photo-cancel":"testActualPaperCoverFilePickerCancelPreservesDraftAndStoredCover"}
FOLDER_STAGES=("extra-newfolder-catalogue-cancel","extra-newfolder-catalogue-before-browser-cancel",
    "extra-newfolder-browser-canceled","extra-newfolder-catalogue-before-form-cancel",
    "extra-newfolder-form-pending","extra-newfolder-form-canceled","extra-newfolder-catalogue-before-create",
    "extra-newfolder-created","extra-newfolder-reopened","extra-newfolder-appearance")
PHOTO_STAGES=("extra-photo-catalogue-selected","extra-photo-unsaved-task","extra-photo-files-open",
    "extra-photo-canceled-editor","extra-photo-cover-retained","extra-photo-reopened-reader","extra-photo-reopened-editor")
MAX_TOTAL=128*1024*1024
PROCESS=r"(?:-|[0-9]+)\s+-?[0-9]+\s+(?:UIKitApplication:com[.]grapsee[.]notes\[[^\]]+\](?:\[[^\]]+\])*|application[.]com[.]grapsee[.]notes(?:[.][0-9]+)*)"

def read_files(directory,kind,entries):
    require(isinstance(entries,dict) and len(entries)<=24,"Actual scoped snapshot manifest invalid")
    values={}
    for sha,size in entries.items():
        require(HEX.fullmatch(sha) and type(size) is int and 0<size<=16*1024*1024,"Actual scoped retained metadata invalid")
        data=bytes_file(directory/f"host-{kind}-{sha}.json")
        require(len(data)==size and digest(data)==sha,"Actual scoped retained source bytes disagree")
        values[sha]=strict_json(data)
    return values

def observation_data(directory,guest,case):
    m=obj(directory/"host-observation-manifest.json")
    require(set(m)=={"guest","case","entries","mediaEntries","finalSHA256","finalMediaSHA256"} and
            m["guest"]==guest and m["case"]==case and m["finalMediaSHA256"] is None,
            "Wrong actual supplemental observer owner/final cleanup")
    docs=read_files(directory,"notebook",m["entries"])
    media=read_files(directory,"media",m["mediaEntries"])
    require(docs and m["finalSHA256"] in docs and sum(m["entries"].values())+sum(m["mediaEntries"].values())<=MAX_TOTAL,
            "Actual notebook snapshot budget or final identity invalid")
    require(len(media)==(1 if case=="photo-cancel" else 0),"Actual unique scoped handoff missing or unexpected")
    rows=[strict_json(line.encode()) for line in raw(directory/"host-observations.jsonl").splitlines()]
    require(len(rows)>=3 and all(set(r)=={"guest","monotonicNs","notebookSHA256","mediaSHA256","pid","processRows",
         "explicitDraftAbsent","packStoreAbsent"} and r["guest"]==guest and type(r["monotonicNs"]) is int and
         r["explicitDraftAbsent"] is True and r["packStoreAbsent"] is True for r in rows),"Actual scoped observer rows missing")
    require(all(a["monotonicNs"]<b["monotonicNs"] for a,b in zip(rows,rows[1:])),"Actual scoped timeline not increasing")
    ordered=[]
    media_seen=set()
    for r in rows:
        pid=r["pid"];process=r["processRows"];n=r["notebookSHA256"];handoff=r["mediaSHA256"]
        require(isinstance(process,list) and all(isinstance(line,str) and re.fullmatch(PROCESS,line) for line in process),
                "Actual scoped process list malformed")
        if pid is not None:require(type(pid) is int and pid>0 and any(re.match(r"^"+str(pid)+r"\s",line) for line in process),"Actual scoped PID not linked")
        else:require(not any(re.match(r"^[0-9]+\s",line) for line in process),"Actual absent PID mismatch")
        if n is not None:
            require(n in docs,"Actual notebook observation missing exact retained bytes")
            if n not in ordered:ordered.append(n)
        else:require(not ordered,"Actual previously existing notebook disappeared")
        if handoff is not None:
            require(handoff in media and n is not None and pid is not None,"Actual handoff has no real current notebook/process owner")
            media_seen.add(handoff)
    require(ordered and set(ordered)==set(docs) and media_seen==set(media) and
            rows[-1]["notebookSHA256"]==m["finalSHA256"] and rows[-1]["mediaSHA256"] is None and
            rows[0]["mediaSHA256"] is None,"Actual scoped retained observations differ")
    return m,rows,docs,ordered,media

def check_new_folder(docs,ordered,final_sha):
    baseline=docs[ordered[0]]
    parsed=fixture_book(json.dumps(baseline).encode())
    initial=parsed["folders"];new=None
    for sha in ordered:
        book=docs[sha]
        require(isinstance(book,dict) and {k:v for k,v in book.items() if k not in ("version","folders")}==
                {k:v for k,v in baseline.items() if k not in ("version","folders")},
                "Actual preexisting notebook/note fields or sparse presence changed during folder creation")
        rows=book.get("folders")
        folders=keyed(rows,"folders")
        require(list(folders)[:len(initial)]==list(initial) and all(folders.get(k)==v for k,v in initial.items()),
                "Actual six existing folder records/order changed")
        added=set(folders)-set(initial)
        if not added:
            require(new is None and book==baseline,"Actual folder create rolled back or baseline changed")
            continue
        require(len(added)==1 and book.get("version")==11,"Actual typed folder persistence has wrong identity/schema")
        fid=next(iter(added));same_id(fid)
        folder=folders[fid]
        require(folder.get("name")==TITLE and folder.get("art")==0 and folder.get("color",0)==0 and folder.get("icon",0)==0 and
          folder.get("cover",-1)==-1 and folder.get("description","")=="" and not folder.get("pinned",False) and
          folder.get("parentId") is None and folder.get("paperIllustration") is None and folder.get("catalogArtworkID")==FOLDER[0] and
          folder.get("catalogArtworkSHA256")==FOLDER[1],"Actual newly created folder metadata differs from native selection")
        art=cover_bytes(folder.get("customCover"),FOLDER);committed_art(art,FOLDER)
        require(new is None or new==folder,"Actual duplicate/stale folder creation or later mutation")
        new=folder
    require(new is not None and docs[final_sha]["folders"]==baseline["folders"]+[new],"Actual exact final typed folder append missing")
    return new

def check_media_owner(checkpoint,committed):
    # Exact C fixture has provenance-bearing original PDF attachment (schema
    # 6). No sticker, explicit draft or imported file is expected here.
    require(isinstance(checkpoint,dict) and set(checkpoint)=={"version","checkpoint"} and checkpoint["version"]==6,
            "Wrong actual file handoff schema")
    cp=checkpoint["checkpoint"]
    require(isinstance(cp,dict) and cp.get("kind")=="cover" and cp.get("previousSavedDraft") is None,
            "Actual handoff is not the exact requested cover-only media owner")
    same_id(cp.get("id"))
    draft=cp.get("draft")
    require(isinstance(draft,dict),"Actual protected editor draft missing")
    same_id(draft.get("id"),NOTE)
    original=draft.get("original")
    require(isinstance(original,dict),"Actual existing-note owner missing from protected draft")
    original_note_unchanged(original,committed)
    old=committed["body"]
    token="- [ ] Choose the launch cover"
    require(old.count(token)==1 and draft.get("body")==old.replace(token,"- [x] Choose the launch cover"),
            "Actual handoff failed to retain the one real unsaved task mutation and original prose")
    for key in ("title","folderId","artworkIndex","customCover","paperCoverIndex","checklistDueAt","hideCover",
          "themeIndex","paperColor","penColor","richVersion","legacyTextSource","kind"):
        require(draft.get(key)==committed.get(key),"Actual handoff changed existing draft metadata "+key)
    for key in ("pinned","favorite","archived"):
        require(draft.get(key) is bool(committed.get(key,False)),"Actual handoff changed draft flag "+key)
    for key in ("tags","attachments"):
        require(draft.get(key)==committed.get(key,[]),"Actual handoff changed actual attachment/tag bytes")
    require(draft.get("storedRichRuns",[])==committed.get("richRuns",[]) and not draft.get("stickerPlacements"),
            "Actual protected draft rich structure differs")
    committed_art(cover_bytes(draft.get("customCover"),COVER),COVER)
    return cp

def check_photo(docs,ordered,final_sha,rows,media):
    initial=fixture_book(json.dumps(docs[ordered[0]]).encode())
    start=initial["target"];seen=None
    require(start.get("paperCoverIndex")==5 and start.get("customCover") is None and not start.get("hideCover"),"Actual old fixture cover differs")
    for sha in ordered:
        parsed=fixture_book(json.dumps(docs[sha]).encode())
        originals_unchanged(initial,parsed,allowed=("customCover","paperCoverIndex","artworkIndex","hideCover"))
        current=parsed["target"]
        prior=initial["document"].get("revisions",[])
        history=parsed["document"].get("revisions",[])
        if current.get("customCover") is None:
            require(seen is None and current.get("paperCoverIndex")==5 and not current.get("hideCover") and history==prior,"Actual stored cover/history unexpectedly changed or reverted")
        else:
            require(len(history)==len(prior)+1 and history[1:]==prior,"Actual intermediate unexpected revision or original history loss")
            original_note_unchanged(history[0]["note"],start)
            require(current.get("paperCoverIndex") is None and current.get("artworkIndex") is None and not current.get("hideCover"),
                    "Actual current catalogue cover has incompatible preset")
            committed_art(cover_bytes(current["customCover"],COVER),COVER)
            if seen is not None:original_note_unchanged(current,seen)
            seen=current
    require(seen is not None,"Actual committed custom catalogue cover not observed")
    final=fixture_book(json.dumps(docs[final_sha]).encode())
    original_note_unchanged(final["target"],seen)
    require(final["target"]["body"]==start["body"],"Actual unsaved task accidentally committed after file Cancel")
    prior=initial["document"].get("revisions",[]);after=final["document"].get("revisions",[])
    require(len(after)==len(prior)+1 and after[1:]==prior,"Actual unexpected revision from Cancel/Undo or unrelated history loss")
    original_note_unchanged(after[0]["note"],start)
    require(len(media)==1,"Actual file Cancel proof must contain one real protected checkpoint")
    digest_key=next(iter(media))
    live=[(index,r) for index,r in enumerate(rows) if r["mediaSHA256"]==digest_key]
    require(len(live)>=2 and len({r["pid"] for _,r in live})==1,"Actual protected handoff has insufficient observations or ambiguous process owner")
    require(live[-1][1]["monotonicNs"]-live[0][1]["monotonicNs"]>=500_000_000,"Actual sustained protected file handoff observation missing")
    transitioned=False
    for r in rows:
        sha=r["notebookSHA256"]
        if sha is None:continue
        n=docs[sha]["notes"]
        current=next(k for k in n if k["id"].lower()==NOTE)
        if current.get("customCover") is not None:transitioned=True
        else:require(not transitioned,"Actual trace reverted stored custom cover")
    for _,r in live:
        saved=fixture_book(json.dumps(docs[r["notebookSHA256"]]).encode())["target"]
        require(saved.get("customCover")==seen["customCover"] and saved["body"]==start["body"],
                "Actual file handoff notebook was not the previously saved cover/body")
        check_media_owner(media[digest_key],saved)
    # No resurrected media record after the actual durable cleanup.
    require(any(r["mediaSHA256"] is None and r["pid"]==live[-1][1]["pid"] for r in rows[live[-1][0]+1:]),
            "Actual same-process file handoff cleanup not observed")
    require(all(r["mediaSHA256"]==digest_key for r in rows[live[0][0]:live[-1][0]+1]),
            "Actual file handoff ownership disappeared and returned")
    return digest_key,live[0][1]["pid"]

def extra_guest(directory,label,build):
    theme,case=label.split("-",1)
    require(theme in ("Light","Dark") and case in METHODS,"Wrong supplemental case")
    g=fields(directory/"guest.txt")
    require(set(g)=={"udid","device","runtime","theme"} and g["theme"]==theme and g["device"].endswith(".iPhone-16") and
      g["runtime"].startswith("com.apple.CoreSimulator.SimRuntime.iOS-"),"Wrong actual dedicated guest/theme")
    same_id(g["udid"]);require(g["udid"]!=build["buildDevice"],"Actual guest reused build device")
    prior=strict_json(bytes_file(directory/"guest-before.json"))
    require(isinstance(prior,list) and len(prior)==1 and prior[0].get("udid")==g["udid"] and prior[0].get("state")=="Booted" and
      prior[0].get("isAvailable") is True and strict_json(bytes_file(directory/"guest-after.json"))==[],"Actual disposable guest lifecycle incomplete")
    require(raw(directory/"preinstall-status.txt").strip().isdigit() and int(raw(directory/"preinstall-status.txt").strip())!=0 and
        raw(directory/"preinstall.log").strip(),"Actual preinstallation absence missing")
    for name in ("appearance-before.txt","appearance-after.txt"):
        require(raw(directory/name).strip().lower()==theme.lower(),"Actual appearance mismatch")
    require(raw(directory/"content-size.txt").strip() and fields(directory/"instrument-request.txt")==dict(method=METHODS[case],theme=theme,case=case),
            "Actual exact native method or content size missing")
    verify_result(directory,OWNER,METHODS[case],g["udid"])
    result=directory/"Native.xcresult"
    require(result.is_dir() and not result.is_symlink(),"Actual supplemental result bundle missing")
    members=list(result.rglob("*"))
    require(members and any(p.is_file() for p in members) and
            all(not p.is_symlink() and (p.is_file() or p.is_dir()) for p in members),
            "Unsafe or empty actual supplemental result bundle")
    require(obj(directory/"code-before.json")==obj(directory/"code-after.json")==build["code"] and
      obj(directory/"artwork-before.json")==obj(directory/"artwork-after.json")==build["artwork"],"Actual same native code/art changed")
    return g

def verify_case(directory,label,build):
    g=extra_guest(directory,label,build);case=label.split("-",1)[1]
    m,rows,docs,ordered,media=observation_data(directory,g["udid"],case)
    captures={key:capture(directory,key) for key in (FOLDER_STAGES if case=="new-folder" else PHOTO_STAGES)}
    if case=="new-folder":
        folder=check_new_folder(docs,ordered,m["finalSHA256"])
        identifier="paper-folder-"+folder["id"]
        for key in ("extra-newfolder-catalogue-cancel","extra-newfolder-catalogue-before-browser-cancel",
                    "extra-newfolder-catalogue-before-form-cancel","extra-newfolder-catalogue-before-create"):
            has(captures,key,"paper-catalogue-cover-"+FOLDER[0],FOLDER[3],"paper-catalogue-cover-apply")
        has(captures,"extra-newfolder-browser-canceled","create-folder-name",TITLE,"paper-folder-cover-0")
        has(captures,"extra-newfolder-form-pending","create-folder-name",TITLE,"save-folder")
        has(captures,"extra-newfolder-form-canceled","paper-folder-create")
        require(identifier not in captures["extra-newfolder-form-canceled"]["hierarchy"],"Actual canceled create exposed new folder ID")
        for key in ("extra-newfolder-created","extra-newfolder-reopened"):
            has(captures,key,identifier,TITLE,"Catalogue folder artwork")
        has(captures,"extra-newfolder-appearance","paper-folder-appearance-preview","paper-folder-appearance-status","Catalogue folder artwork")
        pid0=captures["extra-newfolder-created"]["pid"];pid1=captures["extra-newfolder-reopened"]["pid"]
        require(all(captures[k]["pid"]==pid0 for k in FOLDER_STAGES[:-2]) and captures[FOLDER_STAGES[-1]]["pid"]==pid1,
                "Actual folder native stages do not share expected processes")
        prove_process(rows,[pid0,pid1])
        initial_rows=[r for r in rows if r["notebookSHA256"]==ordered[0] and r["pid"]==pid0]
        require(len(initial_rows)>=2 and initial_rows[-1]["monotonicNs"]-initial_rows[0]["monotonicNs"]>=500_000_000 and
                any(r["notebookSHA256"]==m["finalSHA256"] and r["pid"]==pid1 for r in rows),"Actual sustained original and final notebook ownership not observed")
        created=False
        for r in rows:
            sha=r["notebookSHA256"]
            if sha is None:continue
            if len(docs[sha]["folders"])==7:created=True
            else:require(not created,"Actual trace reverted newly created folder")
        details=dict(newFolderId=folder["id"],folderSourceDigest=FOLDER[1],actualProcess=[pid0,pid1])
        proof_name="authentic-extra-newfolder-functional"
    else:
        handoff,pid=check_photo(docs,ordered,m["finalSHA256"],rows,media)
        has(captures,"extra-photo-catalogue-selected","paper-catalogue-cover-"+COVER[0],COVER[3],"paper-catalogue-cover-apply")
        has(captures,"extra-photo-unsaved-task","note-title","Choose the launch cover","editor-undo")
        has(captures,"extra-photo-files-open","Cancel")
        has(captures,"extra-photo-canceled-editor","note-title","Choose the launch cover","editor-save")
        has(captures,"extra-photo-cover-retained","editor-custom-cover-preview","Custom image")
        has(captures,"extra-photo-reopened-reader","detail-note-cover","Launch brief.pdf","2 pages")
        has(captures,"extra-photo-reopened-editor","editor-custom-cover-preview","Custom image")
        later=captures["extra-photo-reopened-reader"]["pid"]
        require(all(captures[k]["pid"]==pid for k in PHOTO_STAGES[:-2]) and captures[PHOTO_STAGES[-1]]["pid"]==later,
                "Actual file picker stages do not share exact process")
        prove_process(rows,[pid,later])
        details=dict(actualMediaCheckpointSHA256=handoff,actualMediaCleanup=True,coverOriginalDigest=COVER[1],
                     actualProcess=[pid,later],filesPickerSelection=False)
        proof_name="authentic-extra-photo-cancel-functional"
    proof=attachment(directory,"diagnostic-paper-"+proof_name+"-proof",".txt")
    require(raw(proof).startswith("NONCANONICAL native functional evidence\n"),"Actual native supplemental functional proof missing")
    for value in captures.values():value.pop("hierarchy");value.pop("facts")
    return dict(passed=True,guest=g,case=case,canonicalCaptures=0,captures=captures,initialSHA256=ordered[0],finalSHA256=m["finalSHA256"],
                proofSHA256=digest(bytes_file(proof)),**details)


LABELS=tuple(f"{theme}-{case}" for theme in ("Light","Dark") for case in METHODS)

def verify_extra_build(root,revision,source):
    required={"tools/paper_iphone_artwork_extra_observer.py","tools/paper_iphone_artwork_extra_receipt.py",
              "tools/test_paper_iphone_artwork_extra_receipt.py","tools/paper-iphone-artwork-extra-case.sh"}
    require(required.issubset(source),"Actual supplemental source and strict verifier missing")
    build=verify_iphone_build(root,revision)
    artwork=obj(root/"build-artwork.json")
    expected={k.removeprefix("ios/App/PaperAssets/"):{"bytes":v["bytes"],"sha256":v["sha256"]}
              for k,v in source.items() if k.startswith("ios/App/PaperAssets/")}
    require(len(artwork)==84 and artwork==expected==obj(root/"artwork-after-fixture.json"),
            "Actual original bundled artwork source/build mismatch")
    build["artwork"]=artwork
    fixture=obj(root/"test-only-media-proof.json")
    expected=obj(TOOL/"paper-batch-c-fixture-manifest.json")["files"]
    require(fixture=={Path(row["path"]).name:{"bytes":row["bytes"],"sha256":row["sha256"]} for row in expected}
            and obj(root/"code-before-fixture.json")==obj(root/"code-after-fixture.json")==build["code"],
            "Actual fixture/code identity differs")
    return build

def seal(root,revision):
    errors=[];source=None;build=None;cases={}
    try:
        source=verify_source(root,revision)
        require(obj(root/"source-manifest-after-cases.json")==obj(root/"source-manifest-before.json"),
                "Actual source changed or unavailable after native journeys")
        build=verify_extra_build(root,revision,source)
    except Exception as e:errors.append("source/build: "+str(e))
    for label in LABELS:
        try:
            require(source is not None and build is not None,"Actual complete source/build proof unavailable")
            cases[label]=verify_case(root/"raw"/label,label,build)
        except Exception as e:cases[label]={"passed":False,"error":str(e)};errors.append(label+": "+str(e))
    guests=[c["guest"]["udid"] for c in cases.values() if c["passed"]]
    if len(guests)!=len(set(guests)):errors.append("Actual guest reused")
    files={}
    for p in sorted(root.rglob("*")):
        if p.is_symlink() or (not p.is_file() and not p.is_dir()):errors.append("Unsafe actual evidence member "+str(p.relative_to(root)))
        elif p.is_file() and p.name!="receipt.json":
            h=hashlib.sha256()
            with p.open("rb") as f:
                for data in iter(lambda:f.read(1024*1024),b""):h.update(data)
            files[p.relative_to(root).as_posix()]=h.hexdigest()
    return dict(format=1,revision=revision,partition="extra-ui",gatePassed=not errors,noncanonical=True,
                canonicalFrames=0,physicalDevice=False,filesPickerSelection=False,hostBuild=build,
                actualSourceCount=len(source) if source is not None else None,cases=cases,errors=errors,rawFileSHA256=files)

def main():
    p=argparse.ArgumentParser();p.add_argument("--evidence",type=Path,required=True);p.add_argument("--revision",required=True)
    a=p.parse_args();r=seal(a.evidence,a.revision)
    (a.evidence/"receipt.json").write_text(json.dumps(r,indent=2,sort_keys=True)+"\n")
    print(json.dumps({"gatePassed":r["gatePassed"],"errors":r["errors"]}));return 0 if r["gatePassed"] else 1

if __name__=="__main__":raise SystemExit(main())
