#!/usr/bin/env python3
"""Strict actual native committed-recovery-copy review and deliberate discard
scope. Fixture writes use real storage; no process-death or canonical credit."""
from pathlib import Path
import argparse,json,re,hashlib,math
from paper_d_offline_smoke_receipt import strict_json,png_pixels
import paper_android_active_journal_receipt as J
D=J.D
require,raw,fields,obj,b,digest,same_id=J.require,J.raw,J.fields,J.obj,J.bytes_file,J.digest,J.same_id
METHOD="com.grapsee.notes.PaperActiveRecoveryDuplicateNativeTest#testActualCommittedDuplicateAndSavedReviewIncarnation"
CASES={theme:(theme,METHOD) for theme in ("Light","Dark")}
WORKFLOW=".github/workflows/paper-android-active-recovery-duplicate-evidence.yml"
TEST="android/app/src/androidTest/java/com/grapsee/notes/PaperActiveRecoveryDuplicateNativeTest.kt"
ORDINARY=("Saved review QA","Actual saved checkpoint writing")
COMMITTED=("Committed recovery QA","Already durable original note")
MARKERS=[
 "actual old Resume Discard Later same-record native callbacks rejected",
 "actual current Resume and Save published exact ordinary checkpoint once",
 "actual committed recovery copies never offered Resume and stale same-record actions kept raw copies",
 "actual current deliberate journal Discard removed only journal kept committed note and both other copies",
 "actual current deliberate committed-copy Discard removed exact copies and not published notes",
]
def verify_source(root,revision):
    before=obj(root/"source-manifest-before.json");after=obj(root/"source-manifest-after.json")
    require(before==after and before.get("revision")==revision and before.get("platform")=="android","Actual source before/after compilation differs")
    files=before.get("files");require(isinstance(files,dict) and len(files)>100,"Actual full Android source inventory absent")
    for path,row in files.items():
        require((path.startswith(("android/","tools/")) or path==WORKFLOW) and not Path(path).is_absolute() and ".." not in Path(path).parts,"Actual source inventory scope invalid")
        require(set(row)=={"blob","sha256","bytes","mode"} and re.fullmatch(r"[0-9a-f]{40}",row["blob"]) and D.HEX.fullmatch(row["sha256"]) and type(row["bytes"]) is int and row["bytes"]>=0 and row["mode"] in ("100644","100755"),"Invalid actual source row")
    require(all(x in files for x in (WORKFLOW,TEST,"tools/paper_android_active_recovery_duplicate_receipt.py","tools/paper_android_active_recovery_duplicate_observer.py","tools/paper-android-active-recovery-duplicate-case.sh","tools/paper_android_active_journal_observer.py","android/app/src/main/java/com/grapsee/notes/ActiveDraftRecoveryStore.kt")),"Actual duplicate recovery source/observer/receipt/workflow absent")
    return dict(count=len(files),sha256=digest(b(root/"source-manifest-before.json")),nativeTest=files[TEST])

def stage_proof(d,theme,_):
    lines=raw(d/"native-stages.txt").splitlines();parsed=[re.fullmatch(r"(\d+) actual (.+)",l) for l in lines]
    logs=[m for l in raw(d/"native-logcat.txt").splitlines() if (m:=re.fullmatch(r"I/PaperActiveRecoveryDuplicateNative\(\s*(\d+)\): (.+)",l))]
    require(lines and all(parsed) and len(logs)==len(lines) and [m.group(2) for m in logs]==lines and len({m.group(1) for m in logs})==1 and int(logs[0].group(1))>0,"Actual same-process native stage/logcat proof missing")
    times=[int(m.group(1)) for m in parsed];values=[m.group(2) for m in parsed]
    markers=["actual disposable saved review Paper "+theme,*MARKERS];selected=[i for i,x in enumerate(values) if x in markers]
    require(times[0]>0 and times==sorted(times) and [values[i] for i in selected]==markers and selected[0]==0 and selected[-1]==len(values)-1 and all(times[a]<times[b] for a,b in zip(selected,selected[1:])),"Actual duplicate recovery milestones missing/repeated/reordered")
    touch=[m.removeprefix("touch ") for m in values if m.startswith("touch ")]
    require(touch==["editor-recovery-later","home-new-note","editor-resume-draft","editor-save",
        "editor-recovery-later","active-recovery-later","home-new-note","editor-recovery-later","tab-more","paper-more-draft-desk",
        "paper-draft-desk-active-review","active-recovery-discard","paper-draft-desk-review","editor-discard-draft"],"Actual genuine ordinary Save and deliberate exact recovery discard touch sequence differs")
    modal_proofs={}
    for tag in ("active-recovery-later","active-recovery-discard"):
        proofpath=d/(tag+"-target-proof.json")
        expected="active modal full48 physical proof "+tag+" sha256="+digest(b(proofpath))
        where=[i for i,x in enumerate(values) if x==expected]
        require(len(where)==1 and where[0]+1<len(values) and values[where[0]+1]=="touch "+tag,"Actual exact modal geometry proof not immediately before single touch")
        modal_proofs[tag]=prove_modal_geometry(obj(proofpath),tag,d)
    require(sum(x.startswith("active modal full48 physical proof ") for x in values)==2,"Unexpected or repeated actual modal target proof")
    return dict(process=int(logs[0].group(1)),actualMilestones=markers,stageCount=len(lines),actualModalTargets=modal_proofs)

def prove_modal_geometry(x,selected,folder=None):
    require(set(x)=={"dialogNodeId","scrollNodeId","actualRetainedOwner","actualRawUnchangedBeforeTouch","other","selected"} and x["actualRetainedOwner"] is True and x["actualRawUnchangedBeforeTouch"] is True,"Actual current dialog owner/raw unchanged proof absent")
    labels={"active-recovery-later":"Later","active-recovery-discard":"Discard recovery copy"}
    require(selected in labels,"Unexpected modal touch")
    ids=[x["dialogNodeId"],x["scrollNodeId"]]
    def rect(v,physical=False):
        require(isinstance(v,list) and len(v)==4 and all(type(a) is int if physical else type(a) in (int,float) and math.isfinite(a) for a in v) and v[2]>v[0] and v[3]>v[1],"Actual invalid modal rectangle")
        return v
    def contains(a,z):return a[0]<=z[0] and a[1]<=z[1] and a[2]>=z[2] and a[3]>=z[3]
    for which,tag in (("other",next(k for k in labels if k!=selected)),("selected",selected)):
        y=x[which];require(set(y)=={"tag","label","nodeId","density","semanticSize","composeBounds","scrollBounds","nativeBounds","windowBounds","nativeWindowId","visibleEnabledUniqueNativeAction","nativeHierarchySHA256","nativeScreenshotSHA256","axReadinessSHA256"} and y["tag"]==tag and y["label"]==labels[tag] and y["visibleEnabledUniqueNativeAction"] is True,"Actual modal action identity/visibility differs")
        ids.append(y["nodeId"]);density=y["density"]
        require(type(density) in (int,float) and math.isfinite(density) and 1<=density<=5,"Actual density invalid")
        c=rect(y["composeBounds"]);v=rect(y["scrollBounds"]);n=rect(y["nativeBounds"],True);w=rect(y["windowBounds"],True);size=y["semanticSize"]
        require(isinstance(size,list) and len(size)==2 and all(type(a) is int and a>0 for a in size) and all(c[i+2]-c[i]>=size[i]-1 and (c[i+2]-c[i])/density>=47.98 and (n[i+2]-n[i])/density>=47.98 for i in (0,1)),"Actual modal action below full48")
        require(contains(v,c) and contains(w,n) and contains([0,0,891,1980],w) and all(abs(n[i]-w[i%2]-c[i])<=.51 for i in range(4)),"Actual native modal action clipped/outside real window or mismatched geometry")
        require(type(y["nativeWindowId"]) is int and y["nativeWindowId"]>=0,"Actual native foreground window ID invalid")
        require(all(isinstance(y[k],str) and D.HEX.fullmatch(y[k]) for k in ("nativeHierarchySHA256","nativeScreenshotSHA256","axReadinessSHA256")),"Actual modal raw sidecar digest invalid")
        if folder is not None:
            name=selected+"-"+tag+"-target";hp=folder/(name+"-hierarchy.txt");pp=folder/(name+".png")
            require(digest(b(hp))==y["nativeHierarchySHA256"] and digest(b(pp))==y["nativeScreenshotSHA256"],"Actual modal raw screenshot/hierarchy digest differs")
            rp=folder/(selected+"-"+tag+"-ax-ready.json")
            require(digest(b(rp))==y["axReadinessSHA256"],"Actual AX readiness raw sidecar digest differs")
            prove_ax_ready(obj(rp),x,y)
            png_pixels(b(pp),891,1980,True)
            lines=raw(hp).splitlines();require(lines and lines[0]=="actual foreground package=com.grapsee.notes","Actual modal foreground hierarchy package differs")
            rect_text=f"bounds=[{n[0]},{n[1]}][{n[2]},{n[3]}]"
            matching=[]
            for i,line in enumerate(lines[1:],1):
                if rect_text not in line or not line.endswith(" enabled=true visible=true clickable=true"):continue
                depth=len(line)-len(line.lstrip());end=i+1
                while end<len(lines) and len(lines[end])-len(lines[end].lstrip())>depth:end+=1
                label_pattern=r"(?:text|contentDescription)="+re.escape(labels[tag])+r"(?= (?:contentDescription|enabled)=)"
                if any(re.search(label_pattern,z) for z in lines[i:end]):matching.append(i)
            require(len(matching)==1,"Actual independent foreground clickable action geometry/label missing or ambiguous")
    require(all(type(i) is int and i>0 for i in ids) and len(set(ids))==4,"Actual modal and two distinct action identities not established")
    require(x["other"]["density"]==x["selected"]["density"] and x["other"]["windowBounds"]==x["selected"]["windowBounds"] and x["other"]["nativeWindowId"]==x["selected"]["nativeWindowId"],"Actual same foreground modal viewport differs")
    return x

def prove_ax_ready(r,modal,action):
    require(set(r)=={"dialogNodeId","scrollNodeId","actionNodeId","tag","label","modalBounds","scrollBounds","actionBounds","observations","acceptedWindowId","stableSamples","stableDurationMillis"} and r["dialogNodeId"]==modal["dialogNodeId"] and r["scrollNodeId"]==modal["scrollNodeId"] and r["actionNodeId"]==action["nodeId"] and r["tag"]==action["tag"] and r["label"]==action["label"] and r["scrollBounds"]==action["scrollBounds"] and r["actionBounds"]==action["composeBounds"] and r["acceptedWindowId"]==action["nativeWindowId"],"Actual AX readiness same rendered owner/geometry differs")
    m=r["modalBounds"];w=action["windowBounds"];n=action["nativeBounds"]
    require(isinstance(m,list) and len(m)==4 and all(type(v) in (int,float) and math.isfinite(v) for v in m) and m[:2]==[0,0] and m[2]>0 and m[3]>0 and all(abs(m[2+i]-(w[2+i]-w[i]))<=.51 for i in (0,1)),"Actual AX modal/root geometry differs")
    rows=r["observations"];count=r["stableSamples"];duration=r["stableDurationMillis"]
    require(isinstance(rows,list) and 2<=len(rows)<=110 and type(count) is int and 2<=count<=len(rows) and type(duration) is int and 160<=duration<=12000,"Actual AX bounded readiness observation missing")
    def physical(v):
        return isinstance(v,list) and len(v)==4 and all(type(a) is int for a in v)
    def geom(a):
        return a[2]>a[0] and a[3]>a[1]
    previous=0
    def same(row):
        return row["rootMatchesModal"] is True and row["rootPackage"]=="com.grapsee.notes" and row["rootWindowId"]==action["nativeWindowId"] and row["rootBounds"]==w and row["expectedNativeBounds"]==n and row["candidates"]==[n]
    for row in rows:
        require(isinstance(row,dict) and set(row)=={"uptimeMillis","rootPackage","rootWindowId","rootBounds","rootMatchesModal","expectedNativeBounds","candidates","actualSameOwnerAndRaw"} and type(row["uptimeMillis"]) is int and row["uptimeMillis"]>previous and row["actualSameOwnerAndRaw"] is True and type(row["rootWindowId"]) is int and (row["rootPackage"] is None or isinstance(row["rootPackage"],str)) and type(row["rootMatchesModal"]) is bool and physical(row["rootBounds"]) and physical(row["expectedNativeBounds"]) and isinstance(row["candidates"],list) and all(physical(a) and geom(a) for a in row["candidates"]),"Actual AX live observation invalid")
        a=row["rootBounds"]
        match=row["rootPackage"]=="com.grapsee.notes" and row["rootWindowId"]>=0 and geom(a) and a[0]>=0 and a[1]>=0 and a[2]<=891 and a[3]<=1980 and all(abs(m[i+2]-(a[i+2]-a[i]))<=.51 for i in (0,1))
        require(row["rootMatchesModal"]==match and all(abs(row["expectedNativeBounds"][i]-a[i%2]-action["composeBounds"][i])<=.51 for i in range(4)) and all(v==row["expectedNativeBounds"] for v in row["candidates"]) and (match or not row["candidates"]),"Actual AX sample root/candidate association differs")
        previous=row["uptimeMillis"]
    require(all(same(row) for row in rows[-count:]) and (count==len(rows) or not same(rows[-count-1])) and rows[-1]["uptimeMillis"]-rows[-count]["uptimeMillis"]==duration and rows[-1]["uptimeMillis"]-rows[0]["uptimeMillis"]<=12000,"Actual exact same unique foreground AX action was not continuously observed")
    return r


def prove_rendered(x,committed=False):
    keys=("Discard","Later") if committed else ("Resume","Discard","Later")
    expected={f"actual{which}{key}NodeId" for which in ("Old","New") for key in keys}|{"actualDifferentReviewToken"}
    require(set(x)==expected and x["actualDifferentReviewToken"] is True,"Actual same-record new modal request missing")
    nodes=[v for k,v in x.items() if k!="actualDifferentReviewToken"]
    require(all(type(i) is int and i>0 for i in nodes) and len(set(nodes))==len(nodes),"Actual old/native fresh action node incarnation reused")
    return x

def exact_draft(d,ident,content):
    require(isinstance(d,dict) and d.get("version")==4 and d.get("draftId")==ident and d.get("original") is None and (d.get("title"),d.get("body"))==content and d.get("attachments")==[] and d.get("tags")==[] and d.get("richVersion")==1 and d.get("runs")==[] and not d.get("stickerPlacements"),"Actual exact synthetic explicit/media draft content differs")
    require(d.get("folder") is None and d.get("pinned") is False and d.get("favorite") is False and d.get("checklist") is False and d.get("customCover") is None,"Actual unexpected synthetic draft metadata")

def prove_records(d):
    result=obj(d/"duplicate-result.json")
    require(set(result)=={"ordinaryNoteId","committedNoteId","committedDraftId","notebookSHA256","explicitSHA256","mediaSHA256","journalSHA256","actualNoResumeWhenCommitted","actualAllCopiesAbsent","actualNotebookUnchanged"} and all(result[k] is True for k in ("actualNoResumeWhenCommitted","actualAllCopiesAbsent","actualNotebookUnchanged")),"Actual final duplicate result flags absent")
    ordinary=same_id(result["ordinaryNoteId"]);committed=same_id(result["committedNoteId"]);same_id(result["committedDraftId"],committed);require(ordinary!=committed,"Two synthetic real note owners not distinct")
    paths={"ordinaryExplicit":"ordinary-explicit-before.json","ordinaryBook":"ordinary-notebook-saved.json","book":"committed-notebook-before.json","explicit":"committed-explicit-before.json","media":"committed-media-before.json","journal":"committed-journal-before.json","final":"committed-notebook-final.json"}
    data={k:b(d/p) for k,p in paths.items()};hashes={k:digest(v) for k,v in data.items()}
    require(all(result[x+"SHA256"]==hashes[y] for x,y in (("notebook","book"),("explicit","explicit"),("media","media"),("journal","journal"))) and data["book"]==data["final"],"Actual committed notebook/copy digests or final bytes changed")
    for i in range(3):require(b(d/f"ordinary-after-stale-{i}.json")==data["ordinaryExplicit"],"Actual obsolete ordinary native action changed bytes")
    for key in ("explicit","media"):require(b(d/f"committed-{key}-after-journal-discard.json")==data[key],"Actual journal-only discard altered other recovery copy")
    rec={k:strict_json(v) for k,v in data.items()}
    exact_draft(rec["ordinaryExplicit"],ordinary,ORDINARY);exact_draft(rec["explicit"],committed,COMMITTED)
    require("mediaHandoff" not in rec["ordinaryExplicit"] and "mediaHandoff" not in rec["explicit"],"Actual explicit checkpoint unexpectedly included media")
    media=rec["media"];ticket=media.get("mediaHandoff")
    require(isinstance(ticket,list) and len(ticket)==6 and ticket[1:]==[committed,"picker","-1","-1",hashes["explicit"]],"Actual media fixture ticket/source base differs")
    same_id(ticket[0]);require(J.exact_equal({k:v for k,v in media.items() if k!="mediaHandoff"},rec["explicit"]),"Actual media and explicit same-record writing differ")
    journal=rec["journal"]
    require(set(journal)=={"version","sessionId","sequence","draft","explicitBaseFingerprint","mediaBaseToken","mediaBaseFingerprint"} and journal["version"]==2 and journal["sequence"]==1 and J.exact_equal(journal["draft"],rec["explicit"]) and journal["explicitBaseFingerprint"]==hashes["explicit"] and journal["mediaBaseFingerprint"]==hashes["media"] and journal["mediaBaseToken"]==ticket[0],"Actual journal exact base/draft/media owner differs")
    same_id(journal["sessionId"])
    old,book=rec["ordinaryBook"],rec["book"];oldnotes=D.actual_notes(old);notes=D.actual_notes(book)
    require(set(oldnotes)=={ordinary} and set(notes)=={ordinary,committed} and J.exact_equal(oldnotes[ordinary],notes[ordinary]),"Actual ordinary Save or committed duplicate changed prior note")
    J.exact_written(notes[ordinary],ordinary,*ORDINARY);J.exact_written(notes[committed],committed,*COMMITTED)
    require(all(notes[i].get("committedDraftId")==i for i in (ordinary,committed)) and J.exact_equal({k:v for k,v in old.items() if k!="notes"},{k:v for k,v in book.items() if k!="notes"}) and not book.get("revisions") and not book.get("deletedNotes"),"Actual fixture commit changed unrelated notebook/history")
    return result,data,hashes,dict(ordinary=prove_rendered(obj(d/"ordinary-rendered-actions.json")),committed=prove_rendered(obj(d/"committed-rendered-actions.json"),True))

def actual_row(x,guest):
    require(isinstance(x,dict) and set(x)=={"guest","bootId","monotonicNs","pid","processRows","private"} and x["guest"]==guest["serial"] and x["bootId"]==guest["bootId"] and type(x["monotonicNs"]) is int and x["monotonicNs"]>0,"Actual scoped same guest observer record invalid")
    pid=x["pid"];pr=x["processRows"]
    require((pid is None and pr==[]) or (type(pid) is int and pid>0 and isinstance(pr,list) and len(pr)==1 and re.fullmatch(str(pid)+r"\s+com[.]grapsee[.]notes",pr[0])),"Actual exact process row invalid")
    require(set(x["private"])=={"notebook","explicit","media","journal"} and all(v is None or isinstance(v,str) and D.HEX.fullmatch(v) for v in x["private"].values()),"Actual observer private hash table invalid");return x

def prove_host(d,guest,native_pid,data,hs):
    initial=actual_row(obj(d/"host-initial.json"),guest);after=actual_row(obj(d/"host-after.json"),guest)
    require(initial["pid"] is None and all(v is None for v in initial["private"].values()) and after["pid"] in (None,native_pid) and after["private"]=={"notebook":hs["book"],"explicit":None,"media":None,"journal":None} and b(d/"host-after-notebook.json")==data["book"],"Actual independent fresh/final committed-copy bytes or absence missing")
    rows=[actual_row(strict_json(l.encode()),guest) for l in raw(d/"host-observations.jsonl").splitlines()]
    require(len(rows)>=3 and initial["monotonicNs"]<rows[0]["monotonicNs"]<rows[-1]["monotonicNs"]<after["monotonicNs"] and all(a["monotonicNs"]<b_["monotonicNs"] for a,b_ in zip(rows,rows[1:])) and all(x["pid"] in (None,native_pid) for x in rows),"Actual independent single-process observer/order invalid")
    known={("notebook",hs["ordinaryBook"]):data["ordinaryBook"],("notebook",hs["book"]):data["book"],("explicit",hs["ordinaryExplicit"]):data["ordinaryExplicit"],("explicit",hs["explicit"]):data["explicit"],("media",hs["media"]):data["media"],("journal",hs["journal"]):data["journal"]}
    observed={}
    for x in rows:
        for k,h in x["private"].items():
            if h is None:continue
            require((k,h) in known,"Actual unexpected synthetic checkpoint/notebook mutation")
            observed[k+":"+h]=len(known[k,h])
    require(obj(d/"host-observed-retained.json")==observed,"Actual independent retained raw inventory differs")
    require({p.name for p in d.glob("host-observed-*-*.json")}=={"host-observed-"+k.replace(":","-")+".json" for k in observed},"Actual content-addressed observed files missing/extra")
    for key,size in observed.items():
        k,h=key.split(":");rawdata=b(d/f"host-observed-{k}-{h}.json")
        require(len(rawdata)==size and rawdata==known[k,h],"Actual independent retained raw mismatch")
    wanted=[
      {"notebook":None,"explicit":hs["ordinaryExplicit"],"media":None,"journal":None},
      {"notebook":hs["book"],"explicit":hs["explicit"],"media":hs["media"],"journal":hs["journal"]},
      {"notebook":hs["book"],"explicit":hs["explicit"],"media":hs["media"],"journal":None},
    ]
    positions=[];last=-1
    for expected in wanted:
        found=[i for i,x in enumerate(rows) if i>last and x["pid"]==native_pid and x["private"]==expected]
        require(found,"Actual independent ordinary/committed/journal-only-discard stable sample missing");last=found[0];positions.append(last)
    return dict(actualSameProcess=native_pid,observedSamples=len(rows),actualOrderedProtectedSampleIndexes=positions,retained=observed)

def captures(d):
    expected={"ordinary-actual-first-modal":("Saved Draft","Resume Draft","Discard Draft","Later"),
    "ordinary-actual-stale-rejected":("Saved Draft","Resume Draft","Discard Draft","Later"),
    "committed-actual-no-resume":("Saved recovery copy","Discard recovery copy","Later"),
    "committed-actual-journal-no-resume":("Interrupted editor recovery",COMMITTED[0],"This exact work is already saved."),
    "committed-actual-review-kept-copies":("Saved recovery copy","Discard recovery copy","Later")}
    result={}
    for name,tokens in expected.items():
        pic=d/(name+".png");hier=d/(name+"-hierarchy.txt");h=raw(hier)
        require(h.splitlines()[0]=="actual foreground package=com.grapsee.notes" and all(t in h for t in tokens),"Actual current recovery modal hierarchy differs "+name)
        if name.startswith("committed"):require("Resume Draft" not in h and "Resume recovery" not in h,"Actual committed copy exposed unsafe Resume")
        value=b(pic);result[name]=dict(pngSHA256=digest(value),hierarchySHA256=digest(b(hier)),pixels=png_pixels(value,891,1980,True))
    return result

def case(d,theme):
    guest=D.android_integrity.verify_case(d,theme,cases=CASES,avd_prefix="paper-android-active-recovery-duplicate",stage_verifier=stage_proof)
    require(raw(d/"runner-status.txt").strip()==raw(d/"native-log-status.txt").strip()=="0","Actual complete observer/native status invalid")
    retry=D.verify_desk_external_retry(d,guest["guest"]);g=dict(guest["guest"],externalLauncherRetry=retry) if retry else guest["guest"]
    result,data,hs,actions=prove_records(d)
    identity=J.prove_pre_action_read_identity(d,"committed-pre-discard-read-identity.json","discard",guest["proof"]["process"],strict_json(data["journal"]),
        {"notebook":hs["book"],"journal":hs["journal"],"explicit":hs["explicit"],"media":hs["media"]})
    return dict(passed=True,guest=g,native=guest["proof"],records=result,rendered=actions,rawDigests=hs,observer=prove_host(d,g,guest["proof"]["process"],data,hs),preActionReadIdentity=identity,captures=captures(d))

def seal(root,revision):
    errors=[];cases={}
    try:source=verify_source(root,revision);build=D.android_integrity.verify_build(root,revision)
    except Exception as e:source=build=None;errors.append("build: "+str(e))
    for theme in CASES:
        try:
            require(build is not None,"Actual exact build proof unavailable");cases[theme]=case(root/"raw"/theme,theme)
        except Exception as e:cases[theme]=dict(passed=False,error=str(e));errors.append(theme+": "+str(e))
    passed=[x for x in cases.values() if x["passed"]]
    boots=[x["guest"]["bootId"] for x in passed]+[x["guest"]["externalLauncherRetry"]["firstBootId"] for x in passed if "externalLauncherRetry" in x["guest"]]
    if len(set(boots))!=len(boots):errors.append("Actual fresh disposable boot reused")
    ids=[x["records"][k] for x in passed for k in ("ordinaryNoteId","committedNoteId")]
    if len(set(ids))!=len(ids):errors.append("Actual independent synthetic note owner reused")
    files={}
    for path in sorted(root.rglob("*")):
        if path.is_symlink():errors.append("Unsafe evidence symlink: "+str(path.relative_to(root)))
        elif path.is_file() and path.name!="receipt.json":
            h=hashlib.sha256()
            with path.open("rb") as stream:
                for block in iter(lambda:stream.read(1024*1024),b""):h.update(block)
            files[str(path.relative_to(root))]=h.hexdigest()
    return dict(format=1,revision=revision,platform="android",scope="actual-committed-recovery-copy-modal-and-discard",gatePassed=not errors,noncanonical=True,canonicalCredit=0,physicalDevice=False,processDeathClaimed=False,actualFixtureSetup="real validated private stores",hostBuild=build,actualSource=source,cases=cases,errors=errors,rawFileSHA256=files)
if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("--evidence",type=Path,required=True);p.add_argument("--revision",required=True);a=p.parse_args();r=seal(a.evidence,a.revision)
    (a.evidence/"receipt.json").write_text(json.dumps(r,indent=2,sort_keys=True)+"\n")
    print(json.dumps(dict(gatePassed=r["gatePassed"],errors=r["errors"])))
    raise SystemExit(0 if r["gatePassed"] else 1)
