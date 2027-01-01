#!/usr/bin/env python3
"""Exact noncanonical Android active-journal two-process native seal.
Synthetic parser fixtures are not device evidence. Phase 1 is deliberately
interrupted and must NEVER be reported as a successful JUnit test."""
from __future__ import annotations
import argparse, json, re
from pathlib import Path
from paper_d_offline_smoke_receipt import strict_json,png_pixels
import paper_draft_desk_receipt as D
from paper_android_active_journal_observer import PRIVATE
require,raw,fields,digest,obj,bytes_file,same_id=D.require,D.raw,D.fields,D.digest,D.obj,D.bytes_file,D.same_id
HEX,UUID=D.HEX,D.UUID
PKG="com.grapsee.notes"
CLASS=PKG+".PaperActiveRecoveryNativeTest"
METHODS=(CLASS+"#testActualPhase1CheckpointBeforeProcessStop",CLASS+"#testActualPhase2ResumeAfterProcessStop")
WORKFLOW=".github/workflows/paper-android-active-journal-evidence.yml"
TEST="android/app/src/androidTest/java/com/grapsee/notes/PaperActiveRecoveryNativeTest.kt"
ORIGINAL_TITLE="Paper recovery QA Original A"
ORIGINAL_BODY="Published writing before interruption"
TITLE="Paper recovery QA Interrupted A"
BODY="Interrupted A latest\nCafe\u0301 বাংলা"
B_TITLE="Paper recovery QA Separate B"
B_BODY="A separate real saved note"
PHASE2=[
 "actual phase2 different native process exact interrupted original recovery prompt",
 "actual Later kept exact prior journal and original notebook",
 "actual B separately saved while exact earlier A journal and original note unchanged",
 "actual Desk review and Resume claimed exact A draft without touching B notebook",
 "actual final Save published exact A once and retained exact B, recovery files absent",
]
READY_KEYS={"pid","actualLifecycle","actualStopped","noteId","draftId","sessionId","sequence","earlierSequence","originalNotebookSHA256","journalSHA256"}
RESULT_KEYS={"priorPid","pid","noteId","draftId","bNoteId","bDraftId","originalSessionId","claimedSessionId","sequence","originalNotebookSHA256","originalJournalSHA256","afterBNotebookSHA256","claimedJournalSHA256","finalNotebookSHA256","actualJournalAbsent","actualExplicitAbsent","actualMediaAbsent","actualOriginalRevisionRetained","actualSeparateBUnchanged"}

def safe_bytes(p):
    require(p.is_file() and not p.is_symlink(),"Unsafe or absent actual file "+p.name)
    return p.read_bytes()

def verify_source(root,revision):
    before=obj(root/"source-manifest-before.json");after=obj(root/"source-manifest-after.json")
    require(before==after and before.get("revision")==revision and before.get("platform")=="android","Actual source before/after compilation differs")
    files=before.get("files");require(isinstance(files,dict) and len(files)>100,"Actual full Android source inventory absent")
    for path,row in files.items():
        require((path.startswith(("android/","tools/")) or path==WORKFLOW) and not Path(path).is_absolute() and ".." not in Path(path).parts,"Actual source inventory scope invalid")
        require(set(row)=={"blob","sha256","bytes","mode"} and re.fullmatch(r"[0-9a-f]{40}",row["blob"]) and HEX.fullmatch(row["sha256"]) and type(row["bytes"]) is int and row["bytes"]>=0 and row["mode"] in ("100644","100755"),"Invalid actual source row")
    require(all(x in files for x in (WORKFLOW,TEST,"tools/paper_android_active_journal_receipt.py","tools/paper_android_active_journal_observer.py","tools/paper-android-active-journal-case.sh","android/app/src/main/java/com/grapsee/notes/ActiveDraftRecoveryStore.kt")),"Actual journal source/observer/receipt/workflow absent")
    return dict(count=len(files),sha256=digest(bytes_file(root/"source-manifest-before.json")),nativeTest=files[TEST])

def verify_guest(d,theme):
    for i,method in enumerate(METHODS,1):require(fields(d/f"phase{i}-request.txt")=={"method":method,"theme":theme},"Wrong actual native phase invocation")
    pre=fields(d/"preflight.txt");post=fields(d/"postflight.txt")
    require(pre==post and set(pre)=={"avd","serial","pid","bootId","sdk","boot","size","density","font","fingerprint","night"},"Actual guest changed or incomplete")
    require(pre["avd"]=="paper-android-active-journal-"+theme and pre["serial"]=="emulator-5556" and pre["pid"].isdigit() and int(pre["pid"])>0 and UUID.fullmatch(pre["bootId"]) and pre["sdk"]=="35" and pre["boot"]=="1","Wrong official disposable guest identity")
    require(pre["size"] in ("Override size: 891x1980","Physical size: 891x1980") and pre["density"] in ("Override density: 360","Physical density: 360") and pre["font"]=="1.0" and ("sdk_gphone" in pre["fingerprint"] or "generic" in pre["fingerprint"]) and pre["night"]==("Night mode: yes" if theme=="Dark" else "Night mode: no"),"Wrong actual native viewport/theme")
    for name in ("adb-devices-before.txt","adb-devices-after-teardown.txt"):
        lines=raw(d/name).splitlines();require(lines and lines[0]=="List of devices attached" and not any(re.match(r"^emulator-5556\s",x) for x in lines),"Actual serial occupied or leaked")
    require(not raw(d/"preinstall-packages.txt").strip(),"Actual disposable guest already had Grapsee APK")
    for name,pkg in (("app",PKG),("test",PKG+".test")):
        result=raw(d/f"install-{name}.txt").splitlines()
        require(result.count("Success")==1 and not any("Failure" in x for x in result),"Actual APK installation failed")
        installed=raw(d/f"{name}-path.txt").splitlines()
        require(len(installed)==1 and re.fullmatch(r"package:/data/app/[^\n]*"+re.escape(pkg)+r"-[^\n]+/base\.apk",installed[0]),"Actual installed APK path invalid")
    focus=raw(d/"launcher-focus.txt").splitlines()
    for phase in ("before-viewport","after-install"):
        samples=[line.removeprefix(phase+" ") for line in focus if line.startswith(phase+" ")]
        require(len(samples)>=3 and all(D.FOCUS.fullmatch(x) for x in samples[-3:]),"Actual launcher stabilization missing: "+phase)
    require(fields(d/"teardown.txt")=={"avd":pre["avd"],"pid":pre["pid"],"bootId":pre["bootId"],"processExited":"true","serialAbsent":"true","avdDeleteSucceeded":"true","avdDirectoryAbsent":"true","avdIniAbsent":"true"},"Actual owned AVD teardown missing")
    raw(d/"avd-delete.txt")
    for name in ("runner-status.txt","phase2-native-log-status.txt","phase2-transport-status.txt"): require(raw(d/name).strip()=="0","Actual phase2 native/observer status failed")
    prove_transport(d)
    retry=D.verify_desk_external_retry(d,pre)
    return dict(pre,externalLauncherRetry=retry) if retry else pre

def prove_transport(d):
    first=raw(d/"phase1-test.log");status1=raw(d/"phase1-transport-status.txt").strip()
    require(status1 in {"0","1"} and not re.search(r"(?m)^OK \(\d+ tests?\)\s*$|FAILURES!!!|Tests run:|INSTRUMENTATION_FAILED|INSTRUMENTATION_ABORTED",first),"Phase1 unexpectedly succeeded/failed normally or local transport timed out")
    # Require genuine interrupted am instrument terminal output, not merely a
    # manufactured absent JUnit marker. Actual host death is separately proved.
    require(re.search(r"(?m)^INSTRUMENTATION_CODE: -?\d+\s*$",first) and re.search(r"(?m)^(?:com[.]grapsee[.]notes[.]PaperActiveRecoveryNativeTest:)?INSTRUMENTATION_RESULT: shortMsg=(?:Process crashed[.]?|Process killed[.]?)\s*$",first),"Actual interrupted native transport terminal record absent")
    second=raw(d/"phase2-test.log")
    require(len(re.findall(r"(?m)^OK \(1 test\)\s*$",second))==1 and not re.search(r"FAILURES!!!|Tests run:|INSTRUMENTATION_FAILED|INSTRUMENTATION_ABORTED",second) and re.search(r"(?m)^"+re.escape(CLASS)+r":\.\s*$",second) and re.search(r"(?m)^Time: [0-9]+(?:\.[0-9]+)?\s*$",second),"Actual phase2 single native test not proven")

def exact_equal(a,b):
    return json.dumps(a,sort_keys=True,ensure_ascii=False,separators=(",",":"))==json.dumps(b,sort_keys=True,ensure_ascii=False,separators=(",",":"))

def exact_written(n,ident,title,body):
    require(isinstance(n,dict) and n.get("id")==ident and n.get("title")==title and n.get("body")==body and n.get("attachments")==[] and not n.get("stickerPlacements") and n.get("richVersion")==1 and n.get("runs")==[],"Actual exact synthetic text-note writing differs")
    for key in ("pinned","favorite","archived","checklist"):require(n.get(key) is False,"Unexpected actual synthetic note metadata "+key)
    require(n.get("folderId") is None and n.get("tags")==[] and n.get("customCover") is None,"Unexpected actual note metadata")

def prove_records(d):
    ready=obj(d/"phase1-ready.json");result=obj(d/"phase2-result.json")
    require(set(ready)==READY_KEYS and ready["actualStopped"] is True and ready["actualLifecycle"]=="CREATED" and type(ready["pid"]) is int and ready["pid"]>0 and type(ready["sequence"]) is int and type(ready["earlierSequence"]) is int and ready["sequence"]>ready["earlierSequence"]>0,"Actual latest STOPPED journal proof absent")
    require(set(result)==RESULT_KEYS and type(result["pid"]) is int and result["pid"]>0 and type(result["priorPid"]) is int and result["priorPid"]==ready["pid"] and result["pid"]!=ready["pid"],"Actual phase2 process identity/result invalid")
    for key in ("actualJournalAbsent","actualExplicitAbsent","actualMediaAbsent","actualOriginalRevisionRetained","actualSeparateBUnchanged"):require(result[key] is True,"Actual phase2 durable assertion missing "+key)
    for key in ("noteId","draftId"):same_id(ready[key]);same_id(result[key],ready[key])
    for key in ("bNoteId","bDraftId","originalSessionId","claimedSessionId"):same_id(result[key])
    same_id(ready["sessionId"],result["originalSessionId"])
    require(result["bNoteId"]==result["bDraftId"] and len({result["noteId"],result["draftId"],result["bNoteId"]})==3 and result["claimedSessionId"]!=ready["sessionId"] and result["sequence"]==ready["sequence"],"Actual note/draft/session identity conflict")
    paths={"old":"phase1-notebook-before-interruption.json","journal":"phase1-journal-stopped.json","afterB":"phase2-notebook-after-B.json","afterBJournal":"phase2-journal-after-B.json","claimed":"phase2-journal-claimed.json","final":"phase2-notebook-final.json"}
    rawfiles={k:bytes_file(d/name) for k,name in paths.items()}
    hs={k:digest(x) for k,x in rawfiles.items()}
    require(ready["originalNotebookSHA256"]==result["originalNotebookSHA256"]==hs["old"] and ready["journalSHA256"]==result["originalJournalSHA256"]==hs["journal"]==hs["afterBJournal"] and result["afterBNotebookSHA256"]==hs["afterB"] and result["claimedJournalSHA256"]==hs["claimed"] and result["finalNotebookSHA256"]==hs["final"],"Actual native original/claimed/final raw hashes differ")
    require(rawfiles["journal"]==rawfiles["afterBJournal"],"Actual B Save overwrote earlier A journal bytes")
    records={k:strict_json(v) for k,v in rawfiles.items()}
    old,b,final=records["old"],records["afterB"],records["final"]
    j,claim=records["journal"],records["claimed"]
    require(set(j)=={"version","sessionId","sequence","draft","explicitBaseFingerprint","mediaBaseToken","mediaBaseFingerprint"} and j["version"]==2 and j["sessionId"]==ready["sessionId"] and j["sequence"]==ready["sequence"] and all(j[x] is None for x in ("explicitBaseFingerprint","mediaBaseToken","mediaBaseFingerprint")),"Actual active recovery base/owner/schema invalid")
    require(exact_equal(claim,dict(j,sessionId=result["claimedSessionId"])),"Actual claimed journal changed sequence, base, original or writing")
    draft=j["draft"];require(draft["draftId"]==ready["draftId"] and draft["version"]==4 and draft["title"]==TITLE and draft["body"]==BODY and draft["attachments"]==[] and not draft.get("stickerPlacements"),"Actual latest protected draft writing/identity differs")
    old_notes,b_notes,final_notes=map(D.actual_notes,(old,b,final))
    a_id,b_id=result["noteId"],result["bNoteId"]
    require(set(old_notes)=={a_id} and set(b_notes)==set(final_notes)=={a_id,b_id},"Actual original/B/final unique note counts differ")
    original=old_notes[a_id];exact_written(original,a_id,ORIGINAL_TITLE,ORIGINAL_BODY)
    # Existing Note snapshot inside the draft has the actual distinct
    # checkpoint codec keys, not the notebook writer aliases.
    aliases={"updatedAt":"updated","folderId":"folder","viewedAt":"viewed","artIndex":"art","createdAt":"created","committedDraftId":"commit"}
    require(exact_equal(draft["original"],{aliases.get(k,k):v for k,v in original.items()}),"Actual journal original snapshot not exact prior notebook note")
    require(exact_equal(b_notes[a_id],original) and exact_equal(final_notes[b_id],b_notes[b_id]),"Actual separate B changed original A or final A changed B")
    exact_written(b_notes[b_id],b_id,B_TITLE,B_BODY)
    require(b_notes[b_id].get("committedDraftId")==b_id,"Actual B draft commit mismatch")
    final_a=final_notes[a_id];exact_written(final_a,a_id,TITLE,BODY)
    require(final_a["committedDraftId"]==ready["draftId"] and type(final_a["updatedAt"]) is int and final_a["updatedAt"]>=original["updatedAt"] and exact_equal(final_a,dict(original,title=TITLE,body=BODY,committedDraftId=ready["draftId"],updatedAt=final_a["updatedAt"])),"Actual final A save changed unrelated original note metadata or wrong owner")
    original_projection={k:v for k,v in old.items() if k!="notes"}
    require(exact_equal({k:v for k,v in b.items() if k!="notes"},original_projection),"Actual separate B changed unrelated notebook fields")
    require(exact_equal({k:v for k,v in final.items() if k not in ("notes","version","revisions")},{k:v for k,v in b.items() if k not in ("notes","version","revisions")}),"Actual final A changed other notebook fields")
    require(not old.get("revisions") and not b.get("revisions") and not old.get("deletedNotes") and not b.get("deletedNotes") and not final.get("deletedNotes") and final.get("version")==10,"Actual original history unexpectedly populated or final history schema invalid")
    rev=final.get("revisions");require(isinstance(rev,list) and len(rev)==1 and set(rev[0])=={"id","note","capturedAt"} and exact_equal(rev[0]["note"],original) and type(rev[0]["capturedAt"]) is int and rev[0]["capturedAt"]>=original["updatedAt"],"Actual single exact original A history not retained")
    same_id(rev[0]["id"])
    return ready,result,rawfiles,hs

def actual_row(x,guest):
    require(isinstance(x,dict) and set(x)=={"guest","bootId","monotonicNs","pid","processRows","private"} and x["guest"]==guest["serial"] and x["bootId"]==guest["bootId"] and type(x["monotonicNs"]) is int and x["monotonicNs"]>0,"Actual independent same guest/process sample invalid")
    v=x["pid"];rows=x["processRows"]
    require((v is None and rows==[]) or (type(v) is int and v>0 and isinstance(rows,list) and len(rows)==1 and re.fullmatch(str(v)+r"\s+"+re.escape(PKG),rows[0])),"Actual exact package PID table proof invalid")
    require(set(x["private"])==set(PRIVATE) and all(v is None or isinstance(v,str) and HEX.fullmatch(v) for v in x["private"].values()) and x["private"]["explicit"] is None and x["private"]["media"] is None,"Actual independent scoped checkpoint/hash proof invalid")
    return x

def prove_host(d,guest,ready,result,files,hs):
    p1,p2=ready["pid"],result["pid"]
    external=bytes_file(d/"phase1-ready.json")
    for name in ("phase1","immediately-before-stop","after-stop","after-phase2"):
        require(bytes_file(d/f"host-{name}-ready.json")==external,"Actual independent private STOPPED marker differs from external native bytes at "+name)
    require(obj(d/"host-initial-ready-state.json")==dict(guest=guest["serial"],bootId=guest["bootId"],pid=None,privateReadyPresent=False),"Actual fresh private readiness marker was not absent")
    progress=raw(d/"phase1-observer.log").splitlines()
    waits=[re.fullmatch(r"ACTUAL_PRIVATE_READY_WAIT attempts=(\d+) elapsedSeconds=(\d+)",line) for line in progress[:-1]]
    terminal=re.fullmatch(r"ACTUAL_PRIVATE_READY_OBSERVED attempts=(\d+)",progress[-1]) if progress else None
    require(waits and all(waits) and terminal and int(waits[0].group(1))==1 and int(waits[0].group(2))==0 and all(int(a.group(1))<int(b.group(1)) and int(a.group(2))<int(b.group(2)) for a,b in zip(waits,waits[1:])) and int(terminal.group(1))>=int(waits[-1].group(1)),"Actual private readiness observer polling/terminal proof absent")
    expected={"notebook":hs["old"],"journal":hs["journal"],"explicit":None,"media":None}
    initial=actual_row(obj(d/"host-initial.json"),guest)
    require(initial["pid"] is None and all(v is None for v in initial["private"].values()),"Actual fresh guest was not empty/no process")
    snapshots=[]
    for label,pid,hashes,book,journal in (
        ("phase1",p1,expected,files["old"],files["journal"]),
        ("immediately-before-stop",p1,expected,files["old"],files["journal"]),
        ("after-stop",None,expected,files["old"],files["journal"]),
        ("after-phase2",None,{"notebook":hs["final"],"journal":None,"explicit":None,"media":None},files["final"],None)):
        x=actual_row(obj(d/f"host-{label}.json"),guest)
        require((x["pid"]==pid if label!="after-phase2" else x["pid"] in (None,p2)) and x["private"]==hashes,"Actual process/checkpoint transition differs at "+label)
        require(bytes_file(d/f"host-{label}-notebook.json")==book,"Actual independent notebook raw differs at "+label)
        if journal is not None:require(bytes_file(d/f"host-{label}-journal.json")==journal,"Actual independent journal raw differs at "+label)
        else:require(not (d/f"host-{label}-journal.json").exists(),"Actual final journal raw unexpectedly retained")
        snapshots.append(x)
    require(initial["monotonicNs"]<snapshots[0]["monotonicNs"]<snapshots[1]["monotonicNs"]<snapshots[2]["monotonicNs"]<snapshots[3]["monotonicNs"],"Actual independent process-stop event order invalid")
    stop=obj(d/"host-force-stop.json")
    require(stop=={"guest":guest["serial"],"bootId":guest["bootId"],"package":PKG,"actualPid":p1,"actualCommand":"am force-stop "+PKG,"status":0} and not safe_bytes(d/"host-force-stop-stderr.txt"),"Actual exact authorized disposable force-stop not proved")
    safe_bytes(d/"host-force-stop-stdout.txt") # Real command may return nothing.
    rows=[actual_row(strict_json(line.encode()),guest) for line in raw(d/"host-phase2-observations.jsonl").splitlines()]
    require(len(rows)>=3 and snapshots[2]["monotonicNs"]<rows[0]["monotonicNs"]<rows[-1]["monotonicNs"]<snapshots[3]["monotonicNs"] and all(a["monotonicNs"]<b["monotonicNs"] for a,b in zip(rows,rows[1:])),"Actual phase2 independent polling/order absent")
    require(all(x["pid"] in (None,p2) for x in rows),"Actual obsolete or unrelated process appeared after stop")
    known={("notebook",hs[k]):files[k] for k in ("old","afterB","final")}
    known.update({("journal",hs[k]):files[k] for k in ("journal","claimed")})
    observed={}
    for row in rows:
        for key,h in row["private"].items():
            if h is None:continue
            require((key,h) in known,"Actual unexpected notebook/journal mutation or intermediate owner")
            observed[key+":"+h]=len(known[key,h])
    require(obj(d/"host-phase2-retained.json")==observed,"Actual content-addressed independent samples inventory differs")
    retained={f"host-phase2-{k}-{h}.json" for k,h in (tuple(x.split(":")) for x in observed)}
    require({p.name for p in d.glob("host-phase2-*-*.json")}==retained,"Actual content-addressed raw files missing or extra")
    for item,size in observed.items():
        k,h=item.split(":");data=bytes_file(d/f"host-phase2-{k}-{h}.json")
        require(data==known[k,h] and len(data)==size,"Actual independently observed raw bytes changed")
    def indexes(book,journal):
        return [i for i,x in enumerate(rows) if x["pid"]==p2 and x["private"]["notebook"]==book and x["private"]["journal"]==journal]
    start=indexes(hs["old"],hs["journal"]);b=indexes(hs["afterB"],hs["journal"]);claim=indexes(hs["afterB"],hs["claimed"])
    require(start and b and claim and start[0]<b[0]<claim[0],"Actual new process did not independently preserve original A during B and then claim same A")
    # Final output independently read again after the true single native method.
    require(snapshots[3]["private"]["notebook"]==hs["final"] and snapshots[3]["private"]["journal"] is None,"Actual final recovery absence not observed")
    return dict(priorPid=p1,newPid=p2,actualSameBoot=True,actualAbsentInterval=True,actualStoppedLifecycle=ready["actualLifecycle"],privateReadySHA256=digest(external),observedSamples=len(rows),originalSamples=len(start),unchangedWhileBSavedSamples=len(b),claimedSamples=len(claim),retained=observed)

def prove_native(d,theme,ready,result):
    lines=raw(d/"native-stages.txt").splitlines()
    parsed=[re.fullmatch(r"(\d+) actual (.+)",l) for l in lines]
    log=[m for l in raw(d/"native-logcat.txt").splitlines() if (m:=re.fullmatch(r"I/PaperActiveRecoveryNative\(\s*(\d+)\): (.+)",l))]
    require(lines and all(parsed) and len(log)==len(lines) and [m.group(2) for m in log]==lines and all(int(m.group(1))>0 for m in log),"Actual native stage file and actual logcat disagree")
    times=[int(m.group(1)) for m in parsed];values=[m.group(2) for m in parsed];pids=[int(m.group(1)) for m in log]
    require(times[0]>0 and times==sorted(times),"Actual native uptime not ordered on same boot")
    markers=["actual phase1 fresh native Paper "+theme,"actual phase1 stopped latest durable journal ready for host process stop",*PHASE2]
    selected=[i for i,m in enumerate(values) if m in markers]
    require([values[i] for i in selected]==markers and all(times[a]<times[b] for a,b in zip(selected,selected[1:])),"Actual two-process native functional stages missing/duplicated/unordered")
    require(pids[:selected[1]+1]==[ready["pid"]]*(selected[1]+1) and pids[selected[1]+1:]==[result["pid"]]*(len(pids)-selected[1]-1) and selected[0]==0 and selected[-1]==len(values)-1,"Actual native stage process ownership differs")
    wanted1=["home-new-note","editor-save", "detail-edit","editor-more","editor-recovery-status"]
    first=[m.removeprefix("touch ") for m in values[:selected[1]] if m.startswith("touch ")]
    require(len(first)==len(wanted1)+1 and first[0:2]==wanted1[:2] and first[2]=="home-note-"+ready["noteId"] and first[3:]==wanted1[2:],"Actual native first create/save/reopen/status touch sequence missing")
    second=[m.removeprefix("touch ") for m in values[selected[1]+1:] if m.startswith("touch ")]
    require(second==["active-recovery-later","home-new-note","editor-save","tab-more","paper-more-draft-desk","paper-draft-desk-active-review","active-recovery-resume","editor-save"],"Actual native Later/B/Desk/Resume/final Save touch sequence differs")
    return dict(stageCount=len(lines),priorPid=ready["pid"],newPid=result["pid"],actualMilestones=markers,actualUptimeMillis=[times[i] for i in selected])

def captures(d):
    needed={
      "phase1-actual-recovery-status":("Current draft recovery copy saved.",),
      "phase2-actual-initial-recovery":(TITLE,"Resume","Later"),
      "phase2-actual-earlier-copy-warning":(B_TITLE,"Earlier recovery copy kept. This editor is not protected yet."),
      "phase2-actual-desk-recovery":(TITLE,"Body preview is hidden.","5 words","characters"),
      "phase2-actual-resumed-original":(TITLE,"Interrupted A latest","Cafe\u0301 বাংলা"),
      "phase2-actual-saved-empty-desk":("My desk","New note"),
    }
    out={}
    for name,tokens in needed.items():
        pic=d/(name+".png");hier=d/(name+"-hierarchy.txt");h=raw(hier)
        require(h.splitlines()[0]=="actual foreground package="+PKG and all(x in h for x in tokens),"Actual native foreground hierarchy missing required state: "+name)
        if name.endswith("saved-empty-desk"):require(TITLE not in h,"Actual final Desk still exposes interrupted title")
        data=bytes_file(pic);out[name]=dict(pngSHA256=digest(data),hierarchySHA256=digest(bytes_file(hier)),pixels=png_pixels(data,891,1980,True))
    return out

def prove_pre_action_read_identity(d,name,action,pid,record,private):
    path=d/name;x=obj(path)
    flags={"actualPromptAvailable","actualReadAvailable","actualSameReferentialRead","actualCurrentDeskRoute",
      "actualReadyForAction","actualPromptRecordMatchesExpected","actualCurrentRecordMatchesExpected","actualDiskRecordMatchesExpected",
      "actualExactCheckpointBase","actualSameEditorCheckpointOwners"}
    keys=flags|{"schemaVersion","action","pid","actualNotebookStatus","actualCanResume","sessionId","sequence","draftId","privateSHA256"}
    require(set(x)==keys and type(x["schemaVersion"]) is int and x["schemaVersion"]==1 and x["action"]==action and action in {"resume","discard"} and
      type(x["pid"]) is int and x["pid"]==pid and pid>0 and all(x[k] is True for k in flags),"Actual current exact referential recovery read/owner proof missing")
    require(x["actualNotebookStatus"]==("EDITABLE" if action=="resume" else "ALREADY_COMMITTED") and
      x["actualCanResume"] is (action=="resume"),"Actual current displayed recovery base/Resume decision differs")
    same_id(x["sessionId"],record["sessionId"]);same_id(x["draftId"],record["draft"]["draftId"])
    require(type(x["sequence"]) is int and x["sequence"]==record["sequence"] and x["sequence"]>0,"Actual current recovery sequence differs")
    require(isinstance(x["privateSHA256"],dict) and set(x["privateSHA256"])=={"notebook","journal","explicit","media"} and
      x["privateSHA256"]==private and all(v is None or isinstance(v,str) and HEX.fullmatch(v) for v in x["privateSHA256"].values()),"Actual current pre-action exact private raw digests differ")
    return dict(sha256=digest(bytes_file(path)),proof=x)

def prove_desk_readiness(d,hs):
    keys={"actualRoute","actualCurrentOwnerAndRead","actualActivityResumedAndFocused",
          "actualRootWindowId","actualRootPackage","actualRootBounds","actualSamples",
          "actualStableMillis","actualJournalSHA256","actualNotebookSHA256","actualNoOtherCheckpoint"}
    proof={}
    for name,notebook,journal in (("phase2-desk-recovery-ready",hs["afterB"],hs["journal"]),
                                  ("phase2-desk-empty-ready",hs["final"],None)):
        path=d/(name+".json");x=obj(path)
        require(set(x)==keys and x["actualRoute"]=="DraftDesk" and x["actualCurrentOwnerAndRead"] is True and
                x["actualActivityResumedAndFocused"] is True and type(x["actualRootWindowId"]) is int and x["actualRootWindowId"]>=0 and
                x["actualRootPackage"]==PKG and x["actualRootBounds"]==[0,0,891,1980] and
                all(x[k] is True for k in ("actualNoOtherCheckpoint",)),"Actual stable current foreground Desk owner/route/window proof missing")
        require(type(x["actualSamples"]) is int and x["actualSamples"]>=2 and type(x["actualStableMillis"]) is int and
                500<=x["actualStableMillis"]<=30000,"Actual bounded current Desk readiness observation incomplete")
        require(x["actualNotebookSHA256"]==notebook and x["actualJournalSHA256"]==journal,
                "Actual current Desk readiness exact notebook/journal bytes differ")
        proof[name]=dict(sha256=digest(bytes_file(path)),proof=x)
    return proof

def case(d,theme):
    guest=verify_guest(d,theme);ready,result,files,hs=prove_records(d)
    identity=prove_pre_action_read_identity(d,"phase2-pre-resume-read-identity.json","resume",result["pid"],strict_json(files["journal"]),
        {"notebook":hs["afterB"],"journal":hs["journal"],"explicit":None,"media":None})
    return dict(passed=True,guest=guest,noteId=result["noteId"],draftId=result["draftId"],separateNoteId=result["bNoteId"],journalSessionId=ready["sessionId"],claimedSessionId=result["claimedSessionId"],sequence=result["sequence"],rawDigests=hs,observer=prove_host(d,guest,ready,result,files,hs),native=prove_native(d,theme,ready,result),preActionReadIdentity=identity,actualDeskReadiness=prove_desk_readiness(d,hs),captures=captures(d))

def seal(root,revision):
    errors=[];cases={}
    try:
        source=verify_source(root,revision);build=D.android_integrity.verify_build(root,revision)
    except Exception as e:source=build=None;errors.append("build: "+str(e))
    for theme in ("Light","Dark"):
        try:
            require(build is not None,"Actual exact build proof unavailable");cases[theme]=case(root/"raw"/theme,theme)
        except Exception as e:cases[theme]=dict(passed=False,error=str(e));errors.append(theme+": "+str(e))
    passed=[x for x in cases.values() if x["passed"]]
    boots=[x["guest"]["bootId"] for x in passed]+[x["guest"]["externalLauncherRetry"]["firstBootId"] for x in passed if "externalLauncherRetry" in x["guest"]]
    if len(set(boots))!=len(boots):errors.append("Actual disposable boot reused")
    ids=[x[k] for x in passed for k in ("noteId","draftId","separateNoteId","journalSessionId","claimedSessionId")]
    if len(set(ids))!=len(ids):errors.append("Actual independent synthetic owner reused")
    files={}
    for p in sorted(root.rglob("*")):
        if p.is_symlink():errors.append("Unsafe evidence symlink: "+str(p.relative_to(root)))
        elif p.is_file() and p.name!="receipt.json":
            import hashlib
            h=hashlib.sha256()
            with p.open("rb") as stream:
                for block in iter(lambda:stream.read(1024*1024),b""):h.update(block)
            files[str(p.relative_to(root))]=h.hexdigest()
    return dict(format=1,revision=revision,platform="android",scope="actual-active-editor-recovery-two-process",gatePassed=not errors,noncanonical=True,canonicalCredit=0,physicalDevice=False,phase1NormalJUnitPassRequired=False,hostBuild=build,actualSource=source,cases=cases,errors=errors,rawFileSHA256=files)

if __name__=="__main__":
    a=argparse.ArgumentParser();a.add_argument("--evidence",required=True,type=Path);a.add_argument("--revision",required=True);v=a.parse_args()
    r=seal(v.evidence,v.revision);(v.evidence/"receipt.json").write_text(json.dumps(r,indent=2,sort_keys=True)+"\n")
    print(json.dumps(dict(gatePassed=r["gatePassed"],errors=r["errors"])))
    raise SystemExit(0 if r["gatePassed"] else 1)
