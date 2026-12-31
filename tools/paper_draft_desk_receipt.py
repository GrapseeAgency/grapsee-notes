#!/usr/bin/env python3
"""Strict independent actual noncanonical Draft Desk evidence; never a layout
or physical-device claim. No synthesized log, asset or receipt input."""
from __future__ import annotations
import argparse
import hashlib
import importlib.util
import json
import math
from pathlib import Path
import re
import sys
from paper_d_offline_smoke_receipt import bounded,strict_json,png_pixels
from paper_iphone_native_status import native_iphone_pass

TOOL=Path(__file__).parent
def component(name):
    spec=importlib.util.spec_from_file_location(name.replace("-","_"),TOOL/(name+".py"))
    mod=importlib.util.module_from_spec(spec);spec.loader.exec_module(mod);return mod
android_integrity=component("paper-android-integrity-receipt")
require=android_integrity.require
raw=android_integrity.raw
fields=android_integrity.fields
UUID=android_integrity.UUID
FOCUS=android_integrity.FOCUS
ANDROID_METHOD="com.grapsee.notes.PaperDraftDeskNativeTest#testActualDraftDeskExplicitRoundtripPrivacyAndOwnership"
IPHONE_METHOD="testActualDraftDeskExplicitRoundtripPrivacyAndRelaunch"
TITLE="Paper Desk QA Cafe\u0301"
BODY="Blue paper\nCafe\u0301 garden"
ANDROID_STAGES=("empty","saved-hidden","explicit-preview","actual-relaunch-preview","actual-resumed","committed-empty")
IPHONE_STAGES=("empty","actual-editor","first-saved-hidden","refreshed-hidden","refresh-back-reentered-hidden","explicit-preview","actual-relaunch-preview","relaunch-hidden","actual-resumed","actual-committed-empty","actual-saved-reopen")
MILESTONES=[
    "actual empty Draft desk displays real New and default privacy",
    "actual tile New and real Save Draft persisted exact source identity and live counts",
    "old actual empty tile cannot create over saved exact draft",
    "old actual Resume after fresh actual read rejected with raw draft unchanged",
    "actual fresh configure request enables private preview only after explicit touch; stale config rejected",
    "actual Activity close and new owner relaunch retained exact draft and explicitly configured preview",
    "actual primary Resume reopens exact durable draft ID title body without overwriting",
    "actual Save published original exact draft once; live desk empty and no private checkpoint remains",
]
HEX=re.compile(r"[0-9a-f]{64}")
def digest(data):return hashlib.sha256(data).hexdigest()
def bytes_file(p):return bounded(p,64*1024*1024)
def obj(p):
    value=strict_json(bytes_file(p));require(isinstance(value,dict),"Actual JSON object absent");return value
def same_id(value,expected=None):
    require(isinstance(value,str) and UUID.fullmatch(value.lower()),"Actual UUID missing")
    if expected is not None:require(value.lower()==expected.lower(),"Actual UUID owner changed")
    return value.lower()
def same_hash(value,data):
    require(isinstance(value,str) and value==digest(data),"Actual byte digest mismatch")
def exact_written(row):
    require(row.get("title")==TITLE and row.get("body")==BODY and row.get("attachments")==[],"Actual exact Unicode title/body or scope differs")
def actual_notes(book):
    notes=book.get("notes")
    require(isinstance(notes,list) and all(isinstance(n,dict) for n in notes),"Actual note list missing")
    ids=[same_id(n.get("id")) for n in notes]
    require(len(ids)==len(set(ids)),"Duplicate durable note ID")
    return dict(zip(ids,notes))
BOOT_IDENTITY_FIELDS={"avd","serial","pid","bootId","sdk","boot"}
FIRST_RETRY_FILES={"adb-devices-before.txt","emulator.log","boot-identity.txt","launcher-focus.txt",
                   "retry-window.txt","retry-last-anr.txt","retry-packages.txt","adb-devices-after-teardown.txt",
                   "avd-delete.txt","teardown.txt"}
LAUNCHER_ANR_FOCUS=re.compile(r"\s*mCurrentFocus=Window\{[^}]*\sApplication Not Responding: com[.]google[.]android[.]apps[.]nexuslauncher\}")
LAUNCHER_ANR_REASON="Reason: Input dispatching timed out (Application does not have a focused window)."

def verify_desk_external_retry(directory:Path,pre:dict):
    """Actual old guest in its own raw directory, never an app/test retry.
    The current successful guest must retain the unchanged normal gates."""
    first=directory/"retry-first";attempt=directory/"preflight-attempt.txt";bootstrap=directory/"boot-identity.txt"
    # The new runner always records both actual bootstrap and attempt count;
    # no success from an older or incomplete evidence directory.
    number=raw(attempt).strip();require(number in {"1","2"},"Wrong actual preflight attempt count")
    expected_identity={k:pre[k] for k in BOOT_IDENTITY_FIELDS}
    require(fields(bootstrap)==expected_identity,"Actual successful guest changed from pre-viewport boot")
    if number=="1":
        require(not first.exists() and not first.is_symlink(),"Unexpected first preflight retry evidence")
        return None
    require(first.is_dir() and not first.is_symlink(),"Actual first external preflight evidence absent")
    require({x.name for x in first.iterdir()}==FIRST_RETRY_FILES and all(x.is_file() and not x.is_symlink() for x in first.iterdir()),
            "Actual first preflight evidence incomplete or contains app/test work")
    old=fields(first/"boot-identity.txt")
    require(set(old)==BOOT_IDENTITY_FIELDS and old["avd"]==pre["avd"] and old["serial"]==pre["serial"] and old["sdk"]=="35" and old["boot"]=="1" and old["pid"].isdigit() and int(old["pid"])>0 and UUID.fullmatch(old["bootId"]) and old["bootId"]!=pre["bootId"],"Actual first/replacement guest identity not distinct")
    for name in ("adb-devices-before.txt","adb-devices-after-teardown.txt"):
        lines=raw(first/name).splitlines();require(lines and lines[0]=="List of devices attached" and not any(re.match(r"^emulator-5556\s",x) for x in lines),"First actual serial was occupied or not torn down")
    emulator=raw(first/"emulator.log")
    require(len(re.findall(r"(?m)^.*androidboot[.]qemu[.]avd_name="+re.escape(old["avd"])+r"\s*$",emulator))==1,"First actual official AVD log identity absent")
    focus=raw(first/"launcher-focus.txt").splitlines()
    require(len(focus)>=3 and all(x.startswith("before-viewport ") for x in focus) and all(LAUNCHER_ANR_FOCUS.fullmatch(x.removeprefix("before-viewport ")) for x in focus[-3:]),"Actual first failure not persistent launcher ANR before viewport")
    window=raw(first/"retry-window.txt");last=raw(first/"retry-last-anr.txt")
    focused=re.findall(r"(?m)^\s*mCurrentFocus=Window\{[^}\n]+\}$",window)
    require(len(focused)==1 and LAUNCHER_ANR_FOCUS.fullmatch(focused[0]) and re.search(r"(?m)^\s*Application at fault: ActivityRecord\{[^}\n]*com[.]google[.]android[.]apps[.]nexuslauncher/[.]NexusLauncherActivity",window) and LAUNCHER_ANR_REASON in last and re.search(r"topResumedActivity=ActivityRecord\{[^}\n]*com[.]google[.]android[.]apps[.]nexuslauncher/[.]NexusLauncherActivity",last),"Actual first current window/lastANR does not prove external Launcher")
    packages=raw(first/"retry-packages.txt").splitlines()
    require(len(packages)==len(set(packages)) and all(re.fullmatch(r"package:[A-Za-z0-9_.]+",x) for x in packages) and "package:com.google.android.apps.nexuslauncher" in packages and not any(x in packages for x in ("package:com.grapsee.notes","package:com.grapsee.notes.test")),"Actual first guest had app/test or package proof absent")
    require(fields(first/"teardown.txt")=={"avd":old["avd"],"pid":old["pid"],"bootId":old["bootId"],"processExited":"true","serialAbsent":"true","avdDeleteSucceeded":"true","avdDirectoryAbsent":"true","avdIniAbsent":"true"},"Actual first exact teardown missing")
    raw(first/"avd-delete.txt")
    return dict(reason="External NexusLauncher ANR before viewport/install/instrumentation",firstBootId=old["bootId"],firstPid=int(old["pid"]),replacementBootId=pre["bootId"],attempts=2)

def verify_android_guest(directory: Path, label: str):
    theme, method = label, ANDROID_METHOD
    request = fields(directory / "instrument-request.txt")
    require(request == {"method": method, "theme": theme}, "wrong actual native invocation")
    pre = fields(directory / "preflight.txt")
    post = fields(directory / "postflight.txt")
    require(pre == post, "actual guest changed during the test")
    require(set(pre) == {"avd", "serial", "pid", "bootId", "sdk", "boot", "size", "density", "font", "fingerprint", "night"},
            "incomplete actual guest fields")
    require(pre["avd"] == f"paper-android-draft-desk-{label}" and pre["serial"] == "emulator-5556"
            and pre["pid"].isdigit() and int(pre["pid"]) > 0 and UUID.fullmatch(pre["bootId"])
            and pre["sdk"] == "35" and pre["boot"] == "1", "wrong actual guest identity")
    require(pre["size"] in {"Override size: 891x1980", "Physical size: 891x1980"}
            and pre["density"] in {"Override density: 360", "Physical density: 360"}
            and pre["font"] == "1.0" and ("sdk_gphone" in pre["fingerprint"] or "generic" in pre["fingerprint"])
            and pre["night"] == ("Night mode: yes" if theme == "Dark" else "Night mode: no"),
            "wrong actual guest viewport/theme/fingerprint")
    for filename in ("adb-devices-before.txt", "adb-devices-after-teardown.txt"):
        devices = raw(directory / filename).splitlines()
        require(devices and devices[0] == "List of devices attached"
                and not any(re.match(r"^emulator-5556\s", x) for x in devices), "actual serial already active or not torn down")
    require(not raw(directory / "preinstall-packages.txt").strip(), "fresh guest already had a Grapsee APK")
    for name, pkg in (("app", "com.grapsee.notes"), ("test", "com.grapsee.notes.test")):
        install = raw(directory / f"install-{name}.txt").splitlines()
        require(install.count("Success") == 1 and not any("Failure" in x for x in install), f"actual {name} install not successful")
        installed = raw(directory / f"{name}-path.txt").splitlines()
        require(len(installed) == 1 and re.fullmatch(r"package:/data/app/[^\n]*" + re.escape(pkg) + r"-[^\n]+/base\.apk", installed[0]),
                f"actual {name} package installation path invalid")
    focus = raw(directory / "launcher-focus.txt").splitlines()
    for phase in ("before-viewport", "after-install"):
        sample = [line.removeprefix(phase + " ") for line in focus if line.startswith(phase + " ")]
        require(len(sample) >= 3 and all(FOCUS.fullmatch(x) for x in sample[-3:]), f"actual launcher did not stabilize {phase}")
    teardown = fields(directory / "teardown.txt")
    require(teardown == {"avd": pre["avd"], "pid": pre["pid"], "bootId": pre["bootId"],
                         "processExited": "true", "serialAbsent": "true", "avdDeleteSucceeded": "true",
                         "avdDirectoryAbsent": "true", "avdIniAbsent": "true"}, "actual exact guest/AVD teardown missing")
    raw(directory / "avd-delete.txt") # Actual avdmanager invocation output, which may be empty.
    require(raw(directory / "instrument-status.txt").strip() == "0", "real instrumentation did not exit 0")
    test_log = raw(directory / "test.log")
    require(len(re.findall(r"(?m)^OK \(1 test\)\s*$", test_log)) == 1
            and not re.search(r"FAILURES!!!|INSTRUMENTATION_FAILED|INSTRUMENTATION_ABORTED|Tests run:", test_log)
            and re.search(r"(?m)^" + re.escape(method.split("#")[0]) + r":\.\s*$", test_log)
            and re.search(r"(?m)^Time: [0-9]+(?:\.[0-9]+)?\s*$", test_log),
            "actual exact single native test did not pass")
    require(raw(directory / "observer-and-runner-status.txt").strip()=="0", "Actual runner/observer did not succeed")
    retry=verify_desk_external_retry(directory,pre)
    return dict(pre,externalLauncherRetry=retry) if retry is not None else pre

def prove_observation(directory,guest,platform,checkpoint,final):
    rows=[strict_json(line.encode()) for line in raw(directory/"host-observations.jsonl").splitlines()]
    require(len(rows)>=3 and all(isinstance(r,dict) and r.get("guest")==guest and
        type(r.get("monotonicNs")) is int and r.get("private",{}).get("media") is None and
        (r.get("preview") is None or type(r.get("preview")) is bool) for r in rows),"Actual scoped observer did not record complete same-guest snapshots")
    require(all(a["monotonicNs"]<b["monotonicNs"] for a,b in zip(rows,rows[1:])),"Actual host observer times not ordered")
    for row in rows:
        require(set(row["private"])=={"notebook","draft","media"} and all(v is None or isinstance(v,str) and HEX.fullmatch(v) for v in row["private"].values()),"Invalid actual observer byte digest")
    h=digest(checkpoint)
    saved=[i for i,r in enumerate(rows) if r["private"]["draft"]==h]
    require(len(saved)>=2 and all(r["private"]["draft"] in (None,h) for r in rows),"Actual independent stable checkpoint missing or changed")
    same_hash(h,bytes_file(directory/"host-checkpoint-draft.json"))
    after=obj(directory/"host-after.json")
    require(after.get("guest")==guest and after.get("private")=={"draft":None,"media":None,"notebook":digest(final)} and after.get("preview") is False,"Actual final independent private read or preview opt-out not proven")
    same_hash(digest(final),bytes_file(directory/"host-after-notebook.json"))
    require(any(rows[i]["preview"] is True and rows[j]["preview"] is False for i in saved for j in saved if j>i),"Actual ordered independent explicit preview opt-in/opt-out not observed while draft present")
    process=None
    if platform=="iphone":
        def pid(r):
            entries=r.get("processRows")
            require(isinstance(entries,list) and all(isinstance(x,str) and re.fullmatch(r"(?:-|[0-9]+)\s+-?[0-9]+\s+(?:UIKitApplication:com[.]grapsee[.]notes\[[^\]]+\](?:\[[^\]]+\])*|application[.]com[.]grapsee[.]notes(?:[.][0-9]+)*)",x) for x in entries),"Actual scoped launchctl rows missing")
            v=r.get("pid")
            if v is not None:require(type(v) is int and v>0 and any(re.match(r"^"+str(v)+r"\s",x) for x in entries),"Actual main app PID not linked")
            return v
        pids=[pid(r) for r in rows]
        sequence=None
        for i in saved:
            if pids[i] is None or rows[i]["preview"] is not True:continue
            for j in saved:
                if j<=i or pids[j] is not None:continue
                for k in saved:
                    if k>j and pids[k] is not None and pids[k]!=pids[i] and rows[k]["preview"] is True:
                        sequence=(pids[i],pids[k],i,j,k);break
                if sequence:break
            if sequence:break
        require(sequence is not None,"Actual same-checkpoint app termination, observed absent interval, and different relaunched PID not proved")
        process=dict(firstPID=sequence[0],relaunchedPID=sequence[1],terminationObserved=True)
    return dict(observedSamples=len(rows),sameCheckpointSamples=len(saved),process=process)

def actual_android_stages(d):
    lines=raw(d/"native-stages.txt").splitlines()
    stages=[re.fullmatch(r"(\d+) actual (.+)",line) for line in lines]
    require(stages and all(stages),"Actual native stage records invalid")
    times=[int(x.group(1)) for x in stages]
    require(times[0]>0 and times==sorted(times),"Native uptime moved backwards")
    matches=[m for l in raw(d/"native-logcat.txt").splitlines() if (m:=re.fullmatch(r"I/PaperDraftDeskNative\(\s*(\d+)\): (.+)",l))]
    require(len(matches)==len(lines) and len({m.group(1) for m in matches})==1 and int(matches[0].group(1))>0 and [m.group(2) for m in matches]==lines,"Actual stage file/logcat do not match exactly")
    markers=[m for m in stages if m.group(2) in MILESTONES]
    require([m.group(2) for m in markers]==MILESTONES and all(int(a.group(1))<int(b.group(1)) for a,b in zip(markers,markers[1:])),"Real native functional milestones missing, repeated or unordered")
    touches=[m.group(2) for m in stages if m.group(2).startswith("touch ")]
    require(touches.count("touch paper-draft-desk-tile")==1 and touches.count("touch paper-draft-desk-resume")==1 and touches.count("touch editor-save-draft")==1 and touches.count("touch editor-save")==1 and touches.count("touch paper-draft-desk-privacy-toggle")==2,"Actual New/Resume/Save/privacy touch evidence missing")
    return dict(pid=int(matches[0].group(1)),actualMilestones=MILESTONES)

def prove_rendered_desk_actions(d,checkpoint,did):
    actions=obj(d/"diagnostic-draft-desk-rendered-actions.json")
    fields_expected={"actualOldResumeNodeId","actualOldTileNodeId","actualNewResumeNodeId","actualNewTileNodeId","actualReadChanged"}
    require(set(actions)==fields_expected and actions["actualReadChanged"] is True,"Actual refreshed native action/read identity proof missing")
    ids=[actions[k] for k in sorted(fields_expected-{"actualReadChanged"})]
    require(all(type(i) is int and i>0 for i in ids) and len(set(ids))==4,"Actual old/current primary and tile native node identity reused")
    states={}
    for label in ("before-refresh","fresh-before-old-actions","after-old-resume","after-old-tile"):
        state=obj(d/f"diagnostic-draft-desk-rendered-{label}.json")
        require(set(state)=={"actualRoute","actualSameReadReference","actualReadIdentity","actualEditorOpen","actualDraftId","actualCanResume","actualPreview","actualCheckpointSHA256"} and state["actualRoute"]=="DraftDesk" and state["actualSameReadReference"] is True and type(state["actualReadIdentity"]) is int and state["actualEditorOpen"] is False and state["actualCanResume"] is True and state["actualPreview"] is False,"Actual stale-action changed editor/route/read/privacy or native proof incomplete: "+label)
        same_id(state["actualDraftId"],did);same_hash(state["actualCheckpointSHA256"],checkpoint)
        require(bytes_file(d/f"diagnostic-draft-desk-rendered-{label}-checkpoint.json")==checkpoint,"Actual stale-action changed durable raw checkpoint: "+label)
        states[label]=state
    fresh=states["fresh-before-old-actions"]["actualReadIdentity"]
    require(fresh!=states["before-refresh"]["actualReadIdentity"] and all(states[x]["actualReadIdentity"]==fresh for x in ("after-old-resume","after-old-tile")),"Actual fresh read changed after obsolete real native callback")
    config=obj(d/"diagnostic-draft-desk-rendered-config.json")
    require(set(config)=={"actualOldPrivacyNodeId","actualNewPrivacyNodeId","actualConfigChanged","actualFreshConfigRetained","actualPreview","actualPreferencePresent","actualCheckpointSHA256"} and all(type(config[k]) is int and config[k]>0 for k in ("actualOldPrivacyNodeId","actualNewPrivacyNodeId")) and config["actualOldPrivacyNodeId"]!=config["actualNewPrivacyNodeId"] and config["actualConfigChanged"] is True and config["actualFreshConfigRetained"] is True and config["actualPreview"] is False and config["actualPreferencePresent"] is False,"Actual old configure request affected the current native action/preview")
    same_hash(config["actualCheckpointSHA256"],checkpoint)
    require(bytes_file(d/"diagnostic-draft-desk-rendered-after-old-privacy-checkpoint.json")==checkpoint,"Actual obsolete privacy callback changed durable checkpoint")
    return dict(actions=actions,states=states,config=config)

def android_case(d,label):
    guest=verify_android_guest(d,label)
    stages=actual_android_stages(d)
    checkpoint=bytes_file(d/"diagnostic-draft-desk-checkpoint-before.json")
    require(checkpoint==bytes_file(d/"diagnostic-draft-desk-checkpoint-relaunch.json"),"Actual relaunch changed explicit draft bytes")
    saved=strict_json(checkpoint);exact_written(saved)
    did=same_id(saved.get("draftId"))
    rendered=prove_rendered_desk_actions(d,checkpoint,did)
    require(saved.get("original") is None and type(saved.get("modified")) is int and saved["modified"]>0,"Actual new explicit draft/updated time not proved")
    final=bytes_file(d/"diagnostic-draft-desk-notebook-actual.json");book=strict_json(final)
    notes=actual_notes(book)
    result=obj(d/"diagnostic-draft-desk-integrity.json")
    same_id(result.get("draftId"),did);nid=same_id(result.get("noteId"))
    require(set(notes)=={nid} and same_id(notes[nid].get("committedDraftId"),did)==did,"Actual one exact committed draft missing")
    exact_written(notes[nid]);require(result.get("title")==TITLE and result.get("body")==BODY and result.get("words")==4 and result.get("graphemes")==22,"Actual native identity/count evidence incomplete")
    for key in ("actualOriginalCheckpointAbsent","actualMediaCheckpointAbsent","actualInitialNotesUnchanged","previewOptOutPersisted"):require(result.get(key) is True,"Actual native "+key+" not proved")
    require(result.get("initialNotebookPresent") is False and result.get("initialNotebookSHA256") is None and not (d/"diagnostic-draft-desk-notebook-before.json").exists(),"Actual fresh notebook unexpectedly present")
    for key,data in (("checkpointSHA256",checkpoint),("relaunchCheckpointSHA256",checkpoint),("notebookSHA256",final)):same_hash(result.get(key),data)
    before=obj(d/"host-before.json")
    require(before.get("guest")==guest["serial"] and before.get("private")=={"draft":None,"media":None,"notebook":None} and before.get("preview") is None,"Independent Android initial empty app not established")
    obs=prove_observation(d,guest["serial"],"android",checkpoint,final)
    captures={}
    for name in ANDROID_STAGES:
        pic=d/f"diagnostic-draft-desk-{name}.png";hier=d/f"diagnostic-draft-desk-{name}-hierarchy.txt"
        h=raw(hier);require(h.startswith("actual foreground package=com.grapsee.notes\n") and "bounds=" in h,"Actual native app hierarchy missing")
        if name in ("saved-hidden","explicit-preview","actual-relaunch-preview"):
            require(TITLE in h and "4 words" in h and "22 characters" in h and "Updated " in h,"Actual saved title/counts/updated missing")
        if name in ("explicit-preview","actual-relaunch-preview","actual-resumed"):require("Blue paper" in h and "garden" in h,"Actual visible writing missing")
        if name=="saved-hidden":require("Body preview is hidden." in h and "Blue paper" not in h,"Actual default-hidden privacy failed")
        if name in ("empty","committed-empty"):require("New note" in h and TITLE not in h,"Actual live empty desk missing")
        data=bytes_file(pic);pixels=png_pixels(data,891,1980,True)
        captures[name]=dict(pngSHA256=digest(data),hierarchySHA256=digest(bytes_file(hier)),pixels=pixels)
    return dict(passed=True,guest=guest,draftId=did,noteId=nid,checkpointSHA256=digest(checkpoint),notebookSHA256=digest(final),observer=obs,native=stages,renderedActions=rendered,captures=captures)

def attachment(directory,stem,ext):
    groups=strict_json(bytes_file(directory/"manifest.json"))
    require(isinstance(groups,list),"Actual XCTest manifest missing")
    pattern=re.compile(re.escape(stem)+r"_(?:0|[1-9][0-9]*)_[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}(?:"+re.escape(ext)+r")?")
    found=[]
    for group in groups:
        require(isinstance(group,dict) and isinstance(group.get("attachments",[]),list),"Actual malformed XCTest attachment group")
        for item in group.get("attachments",[]):
            name=item.get("suggestedHumanReadableName");file=item.get("exportedFileName")
            if isinstance(name,str) and (name==stem or pattern.fullmatch(name)):
                require(isinstance(file,str) and Path(file).name==file and file.endswith(ext),"Actual original attachment extension/path differs")
                found.append(file)
    require(len(found)==1,"Actual unique exact original XCTest attachment missing: "+stem)
    return directory/found[0]

def iphone_raw_capture(directory,name,pid):
    stem="diagnostic-paper-draft-desk-"+name
    pic=attachment(directory,stem,".png");hier=attachment(directory,stem+"-hierarchy",".txt")
    h=raw(hier)
    require(h.startswith("NONCANONICAL actual Draft desk "+name+"\n"),"Wrong exact noncanonical native stage")
    app=re.findall(r"(?m)^(?:Optional\()?Attributes: Application, [^\n]*?pid: (\d+), label: 'Grapsee Notes'\s*$",h)
    require(app==[str(pid)],"Actual XCUI stage foreground app PID mismatch")
    windows=re.findall(r"(?m)^\s*Window \(Main\),[^\n]*?\{\{([-0-9.]+),\s*([-0-9.]+)\},\s*\{([0-9.]+),\s*([0-9.]+)\}\}\s*$",h)
    require(len(windows)==1,"Actual unique Main iPhone Window missing")
    x,y,w,hp=map(float,windows[0]);require(abs(x)<=1 and abs(y)<=1 and (w,hp)==(393,852),"Wrong actual iPhone portrait viewport")
    orientation=component("paper_iphone_capture_orientation")
    encoded,exif,display=orientation.inspect_png(pic)
    require(exif in (None,1) and encoded==display and abs(display[0]-3*w)<=2 and abs(display[1]-3*hp)<=2,"Wrong actual portrait encoded PNG scale or EXIF")
    if name in ("first-saved-hidden","refreshed-hidden","refresh-back-reentered-hidden","relaunch-hidden","explicit-preview","actual-relaunch-preview"):
        for token in ("paper-draft-desk-saved-title","4 words","22 characters","Changed ","paper-draft-desk-resume",TITLE):require(token in h,"Actual saved UI missing "+token)
    if name in ("first-saved-hidden","refreshed-hidden","refresh-back-reentered-hidden","relaunch-hidden"):
        require("paper-draft-desk-saved-preview" not in h and "Blue paper" not in h,"Actual hidden privacy leakage")
    if name in ("explicit-preview","actual-relaunch-preview"):require("paper-draft-desk-saved-preview" in h and "Blue paper" in h and "garden" in h,"Actual opted-in view missing")
    if name in ("actual-editor","actual-resumed"):require("note-title" in h and "note-body" in h and TITLE in h and "Blue paper" in h and "garden" in h,"Actual editor exact text/hierarchy absent")
    if name in ("empty","actual-committed-empty"):require("paper-draft-desk-empty" in h and "paper-draft-desk-new" in h and "paper-draft-desk-saved-title" not in h,"Actual empty policy not shown")
    if name=="actual-saved-reopen":require("expanded-detail" in h and "detail-title-resting" in h and TITLE in h,"Actual independently reopened note absent")
    data=bytes_file(pic);pixels=png_pixels(data,*display,True)
    return dict(pngSHA256=digest(data),hierarchySHA256=digest(bytes_file(hier)),encoded=list(encoded),actualPid=pid,pixels=pixels)

def verify_iphone_refresh_reentry(d):
    proof=attachment(d,"diagnostic-paper-draft-desk-refresh-reentry-proof",".txt")
    values=fields(proof)
    keys=("refreshStarted","refreshReturned","backReturned","reentered")
    require(set(values)==set(keys)|{"actualLoadingObserved","actualMoreReturned","actualSameSavedContentAndPrivacy"} and values["actualLoadingObserved"] in ("true","false") and values["actualMoreReturned"]=="true" and values["actualSameSavedContentAndPrivacy"]=="true","Actual native Refresh/Back/re-entry proof incomplete")
    times=[float(values[x]) for x in keys]
    require(all(math.isfinite(t) and t>0 for t in times) and times[0]<=times[1]<=times[2]<times[3],"Actual native Refresh/Back/re-entry clock order invalid")
    # This is truthful observation of the actual UI; a race/cancellation
    # is never inferred merely from rapid sequential touches.
    return dict(actualUptimeSeconds=dict(zip(keys,times)),actualLoadingObserved=values["actualLoadingObserved"]=="true",actualBackToMore=True,actualSavedContentAndPrivacyRetained=True,actualWorkerCancellationClaimed=False,proofSHA256=digest(bytes_file(proof)))

def verify_iphone_build(root,revision):
    require(fields(root/"revision.txt")=={"sha":revision} and re.fullmatch(r"[0-9a-f]{40}",revision),"Wrong actual iPhone source revision")
    require(raw(root/"core-status.txt").strip()=="0","Actual Swift host tests not successful")
    matches=re.findall(r"(?m)^\s*Executed (\d+) tests?, with (\d+) failures? \((\d+) unexpected\)",raw(root/"core-tests.log"))
    require(matches and max(int(t[0]) for t in matches)>0 and all(t[1:]==("0","0") for t in matches),"Actual Swift complete host results missing")
    build=raw(root/"build.log");require("** TEST BUILD SUCCEEDED **" in build and "** TEST BUILD FAILED **" not in build,"Actual Xcode test build not established")
    require("Xcode " in raw(root/"xcode-version.txt"),"Actual Xcode version missing")
    deleted=raw(root/"build-device-deleted.txt").strip();same_id(deleted)
    code=obj(root/"build-code.json");expected={"GrapseeNotes.app/GrapseeNotes"}
    tests=[k for k in code if re.fullmatch(r"[^/]+UITests-Runner[.]app/PlugIns/GrapseeNotesUITests[.]xctest/GrapseeNotesUITests",k)]
    require(len(tests)==1,"Actual exact built XCTest executable missing")
    expected.update(tests)
    if re.search(r"(?m)^\s*Ld .*GrapseeNotes[.]app/GrapseeNotes[.]debug[.]dylib ",build) or "GrapseeNotes.app/GrapseeNotes.debug.dylib" in code:expected.add("GrapseeNotes.app/GrapseeNotes.debug.dylib")
    require(set(code)==expected and all(set(v)=={"bytes","sha256"} and type(v["bytes"]) is int and v["bytes"]>0 and HEX.fullmatch(v["sha256"]) for v in code.values()),"Actual complete code identity not proved")
    return dict(tests=max(int(x[0]) for x in matches),code=code,buildDevice=deleted)

def iphone_case(d,label,build):
    g=fields(d/"guest.txt");require(set(g)=={"udid","device","runtime","theme"} and g["theme"]==label and g["device"].endswith(".iPhone-16") and g["runtime"].startswith("com.apple.CoreSimulator.SimRuntime.iOS-"),"Wrong actual fresh guest type/theme")
    same_id(g["udid"]);require(g["udid"]!=build["buildDevice"],"Actual build simulator reused")
    guest_before=strict_json(bytes_file(d/"guest-before.json"))
    require(isinstance(guest_before,list) and len(guest_before)==1 and guest_before[0].get("udid")==g["udid"] and guest_before[0].get("state")=="Booted" and guest_before[0].get("isAvailable") is True,"Actual exact live guest missing")
    require(strict_json(bytes_file(d/"guest-after.json"))==[],"Actual fresh iPhone not deleted")
    require(raw(d/"preinstall-status.txt").strip().isdigit() and int(raw(d/"preinstall-status.txt").strip())!=0 and raw(d/"preinstall.log").strip(),"Actual preinstall app absence not established")
    for p in ("appearance-before.txt","appearance-after.txt"):require(raw(d/p).strip().lower()==label.lower(),"Actual iPhone appearance mismatch")
    require(raw(d/"content-size.txt").strip(),"Actual native content size missing")
    require(fields(d/"instrument-request.txt")=={"method":IPHONE_METHOD,"theme":label} and native_iphone_pass(d),"Actual exact iPhone XCTest failed")
    require(re.search(r"(?m)^\s*Test Case '-\[(?:[^ ]+[.])?PaperBatchDJourneyUITests "+IPHONE_METHOD+r"\]' passed ",raw(d/"test.log")),"Actual exact requested XCTest log missing")
    require(obj(d/"code-before.json")==obj(d/"code-after.json")==build["code"],"Actual built app/test code changed")
    summary=obj(d/"actual-xcresult-summary.json")
    for key,number in (("totalTestCount",1),("passedTests",1),("failedTests",0),("skippedTests",0)):require(type(summary.get(key)) is int and summary[key]==number,"Actual native result count differs")
    require(summary.get("result")=="Passed" and not summary.get("testFailures") and summary.get("expectedFailures",0)==0,"Actual native result not a clean pass")
    configs=summary.get("devicesAndConfigurations")
    require(isinstance(configs,list) and len(configs)==1 and configs[0].get("device",{}).get("deviceId")==g["udid"] and configs[0]["device"].get("modelName")=="iPhone 16" and configs[0]["device"].get("platform")=="iOS Simulator","Actual native xcresult simulator identity mismatch")
    cases=list(component("paper-storage-iphone-receipt").case_nodes(obj(d/"actual-xcresult-tests.json")))
    require(len(cases)==1 and cases[0][0].get("result")=="Passed" and any("PaperBatchDJourneyUITests" in piece for piece in cases[0][1]) and any(str(cases[0][0].get(key,"")).removesuffix("()").split("/")[-1].split(".")[-1]==IPHONE_METHOD for key in ("name","nodeIdentifier")),"Actual one exact native method result absent")
    checkpoint=bytes_file(d/"host-checkpoint-draft.json");document=strict_json(checkpoint)
    saved=document.get("draft");require(isinstance(saved,dict) and saved.get("original") is None and saved.get("attachments")==[],"Actual fresh explicit private draft missing")
    exact_written(saved);did=same_id(saved.get("id"));require(type(saved.get("updatedAt")) in (int,float) and math.isfinite(saved["updatedAt"]) and saved["updatedAt"]>0,"Actual draft updated timestamp missing")
    final=bytes_file(d/"host-after-notebook.json");book=strict_json(final)
    initial=bytes_file(d/"host-before-notebook.json")
    require(initial==bytes_file(d/"host-checkpoint-notebook.json"),"Actual explicit draft changed persisted notebook before real Save")
    oldbook=strict_json(initial);oldnotes=actual_notes(oldbook);notes=actual_notes(book)
    require(len(oldnotes)==30 and set(notes)==set(oldnotes)|{did} and did not in oldnotes and all(notes[i]==oldnotes[i] for i in oldnotes),"Real notebook did not retain all 30 original fixture records exactly")
    new=notes[did];require(new.get("title")==TITLE and new.get("body")==BODY and new.get("attachments",[])==[],"Exact new real note title/body not preserved")
    require(all(oldbook.get(k)==book.get(k) for k in set(oldbook)|set(book) if k not in ("notes","recentSearches")),"Unrelated notebook metadata changed")
    require(book.get("recentSearches") in (oldbook.get("recentSearches"),["Paper Desk QA"]), "Unrelated real search history changed")
    obs=prove_observation(d,g["udid"],"iphone",checkpoint,final)
    first=obs["process"]["firstPID"];second=obs["process"]["relaunchedPID"]
    captures={}
    for name in IPHONE_STAGES:
        captures[name]=iphone_raw_capture(d,name,first if name in ("empty","actual-editor","first-saved-hidden","refreshed-hidden","refresh-back-reentered-hidden","explicit-preview") else second)
    proof=attachment(d,"diagnostic-paper-draft-desk-functional-proof",".txt")
    require("NONCANONICAL native functional evidence" in raw(proof) and "Independent actual private checkpoint/notebook identity and bytes required." in raw(proof),"Actual native functional proof missing")
    return dict(passed=True,guest=g,draftId=did,noteId=did,checkpointSHA256=digest(checkpoint),notebookSHA256=digest(final),observer=obs,refreshReentry=verify_iphone_refresh_reentry(d),captures=captures,proofSHA256=digest(bytes_file(proof)))

def verify_source(root,revision,platform):
    before=obj(root/"source-manifest-before.json");after=obj(root/"source-manifest-after.json")
    require(before==after and before.get("revision")==revision and before.get("platform")==platform,"Actual tracked source before/after compilation differs")
    files=before.get("files");require(isinstance(files,dict) and len(files)>100,"Actual full platform source inventory absent")
    folder="android/" if platform=="android" else "ios/"
    workflow=".github/workflows/paper-"+platform+"-draft-desk-evidence.yml"
    test="android/app/src/androidTest/java/com/grapsee/notes/PaperDraftDeskNativeTest.kt" if platform=="android" else "ios/UITests/PaperBatchDJourneyUITests.swift"
    for path,row in files.items():
        require(path.startswith((folder,"tools/")) or path==workflow,"Out-of-scope source inventory")
        require(not Path(path).is_absolute() and ".." not in Path(path).parts and set(row)=={"blob","sha256","bytes","mode"} and re.fullmatch(r"[0-9a-f]{40}",row["blob"]) and HEX.fullmatch(row["sha256"]) and type(row["bytes"]) is int and row["bytes"]>=0 and row["mode"] in ("100644","100755"),"Invalid actual tracked source proof")
    require(all(x in files for x in (workflow,test,"tools/paper_draft_desk_receipt.py","tools/paper_draft_desk_observer.py")),"Actual native source/observer/receipt/workflow inventory missing")
    return dict(count=len(files),sha256=digest(bytes_file(root/"source-manifest-before.json")),nativeTest=files[test])

def seal(root,revision,platform):
    errors=[]
    try:
        source=verify_source(root,revision,platform)
        build=android_integrity.verify_build(root,revision) if platform=="android" else verify_iphone_build(root,revision)
    except Exception as e:build=None;source=None;errors.append("build: "+str(e))
    cases={}
    for theme in ("Light","Dark"):
        try:
            require(build is not None,"Actual complete build proof unavailable")
            d=root/"raw"/theme
            cases[theme]=android_case(d,theme) if platform=="android" else iphone_case(d,theme,build)
        except Exception as e:cases[theme]={"passed":False,"error":str(e)};errors.append(theme+": "+str(e))
    passed=[x for x in cases.values() if x["passed"]]
    ids=[x["guest"]["bootId" if platform=="android" else "udid"] for x in passed]
    if platform=="android":ids.extend(x["guest"]["externalLauncherRetry"]["firstBootId"] for x in passed if "externalLauncherRetry" in x["guest"])
    if len(ids)!=len(set(ids)):errors.append("Fresh guest identity was reused")
    if len(passed)==2 and passed[0]["draftId"]==passed[1]["draftId"]:errors.append("Synthetic created draft identity was reused")
    files={}
    for path in sorted(root.rglob("*")):
        if path.is_symlink():errors.append("Unsafe evidence symlink: "+str(path.relative_to(root)))
        elif path.is_file() and path.name!="receipt.json":
            with path.open("rb") as stream:
                h=hashlib.sha256()
                for block in iter(lambda:stream.read(1024*1024),b""):h.update(block)
            files[str(path.relative_to(root))]=h.hexdigest()
    return dict(format=1,revision=revision,platform=platform,gatePassed=not errors,noncanonical=True,physicalDevice=False,systemWidget=False,canonicalCredit=0,hostBuild=build,actualSource=source,cases=cases,errors=errors,rawFileSHA256=files)

def main():
    p=argparse.ArgumentParser();p.add_argument("--platform",choices=("android","iphone"),required=True);p.add_argument("--evidence",type=Path,required=True);p.add_argument("--revision",required=True)
    args=p.parse_args();report=seal(args.evidence,args.revision,args.platform)
    (args.evidence/"receipt.json").write_text(json.dumps(report,indent=2,sort_keys=True)+"\n")
    print(json.dumps({"gatePassed":report["gatePassed"],"errors":report["errors"]}))
    raise SystemExit(0 if report["gatePassed"] else 1)

if __name__=="__main__":main()
