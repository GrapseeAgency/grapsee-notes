#!/usr/bin/env python3
"""Strict actual native external DocumentsUI Cancel and active draft
scope. Actual UI only, no fixture writes; no process-death or canonical credit."""
from pathlib import Path
import argparse,json,re,hashlib
from paper_d_offline_smoke_receipt import strict_json,png_pixels
import paper_android_active_journal_receipt as J
D=J.D
require,raw,fields,obj,b,digest,same_id=J.require,J.raw,J.fields,J.obj,J.bytes_file,J.digest,J.same_id
METHOD="com.grapsee.notes.PaperActiveRecoveryMediaNativeTest#testActualExternalPickerCancelProtectsCurrentAndEarlierRecovery"
CASES={theme:(theme,METHOD) for theme in ("Light","Dark")}
WORKFLOW=".github/workflows/paper-android-active-recovery-media-evidence.yml"
TEST="android/app/src/androidTest/java/com/grapsee/notes/PaperActiveRecoveryMediaNativeTest.kt"
import paper_android_active_recovery_duplicate_receipt as C
def verify_source(root,revision):
    before=obj(root/"source-manifest-before.json");after=obj(root/"source-manifest-after.json")
    require(before==after and before.get("revision")==revision and before.get("platform")=="android","Actual source before/after compilation differs")
    files=before.get("files");require(isinstance(files,dict) and len(files)>100,"Actual full Android source inventory absent")
    for path,row in files.items():
        require((path.startswith(("android/","tools/")) or path==WORKFLOW) and not Path(path).is_absolute() and ".." not in Path(path).parts,"Actual source inventory scope invalid")
        require(set(row)=={"blob","sha256","bytes","mode"} and re.fullmatch(r"[0-9a-f]{40}",row["blob"]) and D.HEX.fullmatch(row["sha256"]) and type(row["bytes"]) is int and row["bytes"]>=0 and row["mode"] in ("100644","100755"),"Invalid actual source row")
    require(all(x in files for x in (WORKFLOW,TEST,"tools/paper_android_active_recovery_media_receipt.py","tools/paper_android_active_recovery_media_observer.py","tools/paper-android-active-recovery-media-case.sh","tools/paper_android_active_journal_observer.py","tools/paper_android_active_recovery_duplicate_receipt.py","tools/paper_android_active_recovery_media_source_proof.py","tools/test_paper_android_active_recovery_media_receipt.py","android/app/src/main/java/com/grapsee/notes/ActiveDraftRecoveryStore.kt")),"Actual external picker recovery source/observer/receipt/workflow absent")
    return dict(count=len(files),sha256=digest(b(root/"source-manifest-before.json")),nativeTest=files[TEST])

A=("Paper media recovery QA Earlier A","Earlier A current writing\nCafe\u0301 বাংলা")
B=("Paper media recovery QA Separate B","Separate B latest text before picker")
PROVIDERS={"com.google.android.documentsui","com.android.documentsui"}
JKEYS={"version","sessionId","sequence","draft","explicitBaseFingerprint","mediaBaseToken","mediaBaseFingerprint"}
DKEYS={"version","draftId","original","title","body","folder","initialFolder","newTags","newFavorite",
       "newArchived","newPinned","needsAttachment","checklist","initialChecklist","tags","favorite","pinned",
       "attachments","art","created","modified","richVersion","runs","initialRichBody","initialRuns",
       "themeIndex","paperColor","penColor","customCover"}
NAMES={"aBefore":"a-before-picker-journal.json","aPicker":"a-picker-journal.json","aMedia":"a-picker-media.json",
       "aAfter":"a-after-cancel-journal.json","bMedia":"b-picker-media.json","bAfter":"b-after-cancel-media.json",
       "aDuringB":"b-after-cancel-earlier-A.json","book":"b-final-notebook.json","aFinal":"b-final-earlier-A.json"}
HASH_MAP={"aBeforeJournalSHA256":"aBefore","aPickerJournalSHA256":"aPicker","aPickerMediaSHA256":"aMedia",
          "aAfterJournalSHA256":"aAfter","bPickerMediaSHA256":"bMedia","bAfterMediaSHA256":"bAfter","bFinalNotebookSHA256":"book"}
RESULT_KEYS=set(HASH_MAP)|{"actualPid","actualNewActivityModel","aDraftId","bDraftId","bNoteId","aBeforeSession",
                          "aPickerSession","aAfterSession","actualAProvider","actualBProvider","actualAJournalKept",
                          "actualBMediaRemovedAfterSave","actualExplicitAbsent"}
MARKERS=[
 "actual A native picker owns exact durable media and journal bridge",
 "actual A native Cancel left exact current journal durable and media absent",
 "actual A Activity destroyed without Save or Discard, exact recovery bytes kept",
 "actual new Activity Later kept exact A journal",
 "actual B native picker owns separate exact media while earlier A journal kept",
 "actual B native Cancel retained exact own media and earlier A journal after checkpoint settled",
 "actual B Save kept exact A journal and genuine Draft Desk review with no media or explicit copy",
]
def stage_proof(d,theme,_):
    lines=raw(d/"native-stages.txt").splitlines()
    parsed=[re.fullmatch(r"(\d+) actual (.+)",l) for l in lines]
    logs=[m for l in raw(d/"native-logcat.txt").splitlines()
          if (m:=re.fullmatch(r"I/PaperActiveRecoveryMediaNative\(\s*(\d+)\): (.+)",l))]
    require(lines and all(parsed) and len(logs)==len(lines) and [m.group(2) for m in logs]==lines
            and len({m.group(1) for m in logs})==1 and int(logs[0].group(1))>0,"Actual native stage/logcat exact same process missing")
    values=[m.group(2) for m in parsed];times=[int(m.group(1)) for m in parsed]
    result=obj(d/"media-result.json")
    require(result.get("actualAProvider") in PROVIDERS and result.get("actualBProvider") in PROVIDERS,
            "Actual external DocumentsUI owner absent")
    back=lambda k:"actual physical Back on native DocumentsUI "+result[k]
    expected=["actual disposable recovery media Paper "+theme,"touch home-new-note","touch editor-attach",MARKERS[0],
              back("actualAProvider"),MARKERS[1],MARKERS[2],"touch active-recovery-later",MARKERS[3],
              "touch home-new-note","touch editor-attach",MARKERS[4],back("actualBProvider"),MARKERS[5],
              "touch editor-save","touch tab-more","touch paper-more-draft-desk",MARKERS[6]]
    require(values==expected and times[0]>0 and times==sorted(times)
            and all(times[i]<times[j] for i,j in zip((0,3,5,6,8,11,13),(3,5,6,8,11,13,17))),"Actual native touch/Cancel/Save stages missing or reordered")
    require(result.get("actualPid")==int(logs[0].group(1)),"Actual native result PID differs")
    return dict(process=int(logs[0].group(1)),actualMilestones=MARKERS,stageCount=len(lines),actualProviderBacks=2)
def exact_draft(d,ident,content):
    C.exact_draft(d,ident,content)
    require(set(d)==DKEYS and all(d[k] is None for k in ("initialFolder","art","initialRichBody","themeIndex","paperColor","penColor"))
            and all(d[k] is False for k in ("newFavorite","newArchived","newPinned","needsAttachment","initialChecklist"))
            and d["newTags"]==d["initialRuns"]==[]
            and type(d["created"]) is int and d["created"]>0 and type(d["modified"]) is int and d["modified"]>=d["created"],
            "Actual synthetic draft metadata or initial source differs")
def media_doc(doc,ident,content):
    require(set(doc)==DKEYS|{"mediaHandoff"},"Actual media draft envelope differs")
    draft={k:v for k,v in doc.items() if k!="mediaHandoff"};exact_draft(draft,ident,content)
    t=doc["mediaHandoff"]
    require(isinstance(t,list) and len(t)==6 and all(isinstance(x,str) for x in t)
            and t[1]==ident and t[2]=="picker" and t[5]=="","Actual pending media exact owner/explicit base differs")
    same_id(t[0]);require(all(re.fullmatch(r"-1|0|[1-9][0-9]*",v) for v in t[3:5]),"Actual media range invalid")
    # These synthetic notes have no surrogate pairs but do contain a
    # decomposed combining cluster; a real editor caret/range remains bounded.
    low,high=map(int,t[3:5]);limit=len(draft["body"].encode("utf-16-le"))//2
    require((low,high)==(-1,-1) or 0<=low<=high<=limit,"Actual media selection out of exact body")
    return draft,t[0]
def journal_doc(j,ident,content,token=None,fingerprint=None):
    require(set(j)==JKEYS and j["version"]==2 and type(j["sequence"]) is int and j["sequence"]>0
            and j["explicitBaseFingerprint"] is None and j["mediaBaseToken"]==token and j["mediaBaseFingerprint"]==fingerprint,
            "Actual journal session/schema/base differs")
    same_id(j["sessionId"]);exact_draft(j["draft"],ident,content)
def prove_records(d):
    result=obj(d/"media-result.json")
    require(set(result)==RESULT_KEYS and type(result["actualPid"]) is int and result["actualPid"]>0
            and all(result[k] is True for k in ("actualNewActivityModel","actualAJournalKept","actualBMediaRemovedAfterSave","actualExplicitAbsent"))
            and result["actualAProvider"] in PROVIDERS and result["actualBProvider"] in PROVIDERS,"Actual native media outcome incomplete")
    a=same_id(result["aDraftId"]);bb=same_id(result["bDraftId"])
    require(same_id(result["bNoteId"])==bb and a!=bb,"Actual distinct A/B owner or B commit invalid")
    data={k:b(d/v) for k,v in NAMES.items()};hs={k:digest(v) for k,v in data.items()}
    require(all(result[k]==hs[v] for k,v in HASH_MAP.items()) and data["aAfter"]==data["aDuringB"]==data["aFinal"]
            and data["bMedia"]==data["bAfter"],"Actual protected A or retained B raw bytes changed")
    rec={k:strict_json(v) for k,v in data.items()}
    ad,at=media_doc(rec["aMedia"],a,A);bd,bt=media_doc(rec["bMedia"],bb,B)
    require(at!=bt,"Actual distinct native media ticket reused")
    for label,token,h in (("aBefore",None,None),("aPicker",at,hs["aMedia"]),("aAfter",None,None)):
        j=rec[label];journal_doc(j,a,A,token,h);same_id(j["sessionId"],result[label+"Session"])
        require(J.exact_equal(j["draft"],ad),"Actual A bridge changed live title/body/metadata")
    require(len({rec[x]["sessionId"] for x in ("aBefore","aPicker","aAfter")})==3
            and rec["aPicker"]["sequence"]==rec["aAfter"]["sequence"]==1,"Actual distinct A bridge/Cancel journal incarnation invalid")
    book=rec["book"];notes=D.actual_notes(book)
    require(set(book)=={"version","notes","folders","tags","collections","recentSearches"} and book["version"]==6
            and book["tags"]==book["collections"]==book["recentSearches"]==[] and set(notes)=={bb},
            "Actual final notebook includes unexpected notes/history/original metadata")
    require(book["folders"]==[dict(id=n.lower(),name=n,art=i,color=0,icon=0,description="",cover=-1)
                             for i,n in enumerate(("Personal","Work","Study","Projects","Ideas","Reading"))],
            "Actual default starter folders changed")
    n=notes[bb];J.exact_written(n,bb,*B)
    require(set(n)=={"id","title","body","updatedAt","folderId","pinned","favorite","archived","tags","attachments","viewedAt","artIndex",
                    "createdAt","checklist","committedDraftId","richVersion","runs","themeIndex","paperColor","penColor","customCover"}
            and n["committedDraftId"]==bb and n["createdAt"]==bd["created"] and type(n["updatedAt"]) is int and n["updatedAt"]>=bd["modified"]
            and all(n[k] is None for k in ("viewedAt","artIndex","themeIndex","paperColor","penColor")),
            "Actual final single B record is not exact current writing/default metadata")
    return result,data,hs,rec
def known_partial_a(j,rec,result):
    original=rec["aBefore"];a=result["aDraftId"]
    journal_doc(j,a,(A[0],""))
    d=j["draft"];final=original["draft"]
    require(j["sessionId"]==original["sessionId"] and j["sequence"]<original["sequence"]
            and d["created"]==final["created"] and d["modified"]<=final["modified"]
            and J.exact_equal(d,dict(final,body="",modified=d["modified"])),
            "Actual unexpected intermediate A journal")
def prove_host(d,guest,native_pid,data,hs,rec,result):
    initial=C.actual_row(obj(d/"host-initial.json"),guest);after=C.actual_row(obj(d/"host-after.json"),guest)
    final={"notebook":hs["book"],"explicit":None,"media":None,"journal":hs["aAfter"]}
    require(initial["pid"] is None and all(x is None for x in initial["private"].values())
            and after["pid"] in (None,native_pid) and after["private"]==final
            and b(d/"host-after-notebook.json")==data["book"] and b(d/"host-after-journal.json")==data["aAfter"],
            "Actual independent fresh/final journal/only-B notebook bytes differ")
    rows=[C.actual_row(strict_json(l.encode()),guest) for l in raw(d/"host-observations.jsonl").splitlines()]
    require(len(rows)>=5 and initial["monotonicNs"]<rows[0]["monotonicNs"]<rows[-1]["monotonicNs"]<after["monotonicNs"]
            and all(x["monotonicNs"]<y["monotonicNs"] for x,y in zip(rows,rows[1:]))
            and all(x["pid"] in (None,native_pid) for x in rows),"Actual independent stable same-process observation order invalid")
    known={("journal",hs[k]):data[k] for k in ("aBefore","aPicker","aAfter")}
    known.update({("media",hs[k]):data[k] for k in ("aMedia","bMedia")})
    known["notebook",hs["book"]]=data["book"]
    retained={};partial=set()
    for row in rows:
        for k,h in row["private"].items():
            if h is None:continue
            if k+":"+h in retained:continue
            payload=b(d/f"host-observed-{k}-{h}.json");require(digest(payload)==h,"Actual independent retained raw SHA mismatch")
            if (k,h) in known:require(payload==known[k,h],"Actual independent native raw byte mismatch")
            elif k=="journal":
                known_partial_a(strict_json(payload),rec,result);partial.add(h)
            elif k=="explicit":
                # A genuine explicit checkpoint can exist transiently during
                # real Save of B. It must be exactly the B media's prior Draft
                # (without its media ticket), never A or unrelated content.
                expected={k:v for k,v in rec["bMedia"].items() if k!="mediaHandoff"}
                require(J.exact_equal(strict_json(payload),expected),"Actual unexpected explicit checkpoint during B Save")
            else:raise ValueError("Actual unexpected media/notebook stable observation")
            retained[k+":"+h]=len(payload)
    require(obj(d/"host-observed-retained.json")==retained and {p.name for p in d.glob("host-observed-*-*.json")}==
            {"host-observed-"+k.replace(":","-")+".json" for k in retained},"Actual independent retained raw inventory differs")
    def state(j=None,m=None,e=None,n=None):return {"notebook":n,"explicit":e,"media":m,"journal":j}
    wanted=[state(hs["aPicker"],hs["aMedia"]),state(hs["aAfter"]),state(hs["aAfter"],hs["bMedia"]),final]
    positions=[];last=-1
    for target in wanted:
        found=[i for i,x in enumerate(rows) if i>last and x["pid"]==native_pid and x["private"]==target]
        # Host after is independently read following the completed native
        # test. The final stable observation may be this exact final read.
        if target==final and not found:require(after["private"]==final,"Actual final state absent");positions.append(len(rows));continue
        require(found,"Actual independent exact A bridge/A Cancel/B retained media stable sample absent");last=found[0];positions.append(last)
    # Once the genuine A post-Cancel slot is observed, it must survive every
    # later stable sample unchanged, including B's native picker and Save.
    require(all(x["private"]["journal"]==hs["aAfter"] for x in rows[positions[1]:]),"Actual earlier A journal removed/replaced during B")
    require(all(x["private"]["notebook"] in (None,hs["book"]) for x in rows) and
            all(x["private"]["media"] not in (hs["bMedia"],) and x["private"]["notebook"] is None and x["private"]["explicit"] is None
                for x in rows[:positions[1]]),"Actual B media/Save appeared before A Cancel")
    require(all(x["private"]["media"]!=hs["aMedia"] for x in rows[positions[1]:]),"Actual obsolete A picker media resurrected")
    require(all(x["private"]["explicit"] is None and x["private"]["notebook"] is None for x in rows[:positions[2]]),
            "Actual B Save appeared before B native picker retained")
    seen_final=False
    for x in rows:
        if x["private"]["notebook"]==hs["book"]:seen_final=True
        if seen_final:require(x["private"]["notebook"]==hs["book"],"Actual committed B notebook disappeared")
    return dict(actualSameProcess=native_pid,actualStableSamples=len(rows),actualOrderedProtectedSampleIndexes=positions,
                actualPartialTitleOnlySnapshots=len(partial),retained=retained)
def prove_picker_focus(d,result,hs):
    lines=raw(d/"native-stages.txt").splitlines()
    backs=[(int(m[1]),m[2]) for line in lines if (m:=re.fullmatch(r"(\d+) actual actual physical Back on native DocumentsUI (.+)",line))]
    require(len(backs)==2,"Actual exactly two provider Back timestamps required")
    pid=result["actualPid"];answer={}
    for index,(letter,owner,draft,journal_hash,media_hash) in enumerate((
        ("a",result["actualAProvider"],result["aDraftId"],hs["aPicker"],hs["aMedia"]),
        ("b",result["actualBProvider"],result["bDraftId"],hs["aAfter"],hs["bMedia"]))):
        stem=letter+"-picker-documents";samples={}
        for role in ("capture","back"):
            prefix=stem+"-"+role+"-focus";raw_dump=b(d/(prefix+".txt"));dump=raw_dump.decode("utf-8",errors="strict");v=obj(d/(prefix+".json"))
            require(set(v)=={"actualOwner","actualRootWindowId","actualRootBounds","actualActivityState","actualActivityFocused","actualDraftId","actualPid","actualUptimeMillis","actualWindowDumpSHA256","actualAxEnumerationAvailable","actualAccessibilityWindows"} and v["actualOwner"]==owner and owner in PROVIDERS and type(v["actualRootWindowId"]) is int and v["actualRootWindowId"]>=0 and v["actualRootBounds"]==[0,0,891,1980] and v["actualActivityState"] in ("STARTED","CREATED") and v["actualActivityFocused"] is False and v["actualDraftId"]==draft and type(v["actualPid"]) is int and v["actualPid"]==pid and type(v["actualUptimeMillis"]) is int and v["actualUptimeMillis"]>0 and v["actualWindowDumpSHA256"]==digest(raw_dump),"Actual current full AX root/paused source Activity/raw window focus proof invalid")
            component=re.escape(owner+"/com.android.documentsui.picker.PickActivity");raw_lines=[line.strip() for line in dump.splitlines()]
            focus=[line for line in raw_lines if line.startswith("mCurrentFocus=")];app=[line for line in raw_lines if line.startswith("mFocusedApp=")];display=[line for line in raw_lines if line.startswith("mTopFocusedDisplayId=")]
            require(len(focus)==len(app)==1 and re.fullmatch(r"mCurrentFocus=Window\{[^\r\n]+ u0 "+component+r"\}",focus[0]) and re.fullmatch(r"mFocusedApp=ActivityRecord\{[^\r\n]+ u0 "+component+r" t[0-9]+\}",app[0]) and display==["mTopFocusedDisplayId=0"],"Actual WindowManager current focused provider PickActivity and display differ")
            ax=v["actualAccessibilityWindows"];require(type(v["actualAxEnumerationAvailable"]) is bool and isinstance(ax,list) and (v["actualAxEnumerationAvailable"] or not ax),"Actual AX window enumeration diagnostic invalid")
            for window in ax:
                require(set(window)=={"id","type","active","focused","package"} and type(window["id"]) is int and type(window["type"]) is int and type(window["active"]) is bool and type(window["focused"]) is bool and (window["package"] is None or isinstance(window["package"],str)),"Actual AX window enumeration row invalid")
            samples[role]=v
        dwell=obj(d/(stem+"-focus-dwell.json"));require(set(dwell)=={"actualOwner","actualPid","actualDraftId","actualStartUptimeMillis","actualEndUptimeMillis","actualSamples","actualJournalSHA256","actualMediaSHA256"} and dwell["actualOwner"]==owner and dwell["actualPid"]==pid and dwell["actualDraftId"]==draft and dwell["actualJournalSHA256"]==journal_hash and dwell["actualMediaSHA256"]==media_hash,"Actual continuous provider/raw owner dwell proof differs")
        require(all(type(dwell[k]) is int for k in ("actualStartUptimeMillis","actualEndUptimeMillis","actualSamples")) and dwell["actualSamples"]>=2 and dwell["actualEndUptimeMillis"]-dwell["actualStartUptimeMillis"]>=2500 and samples["capture"]["actualUptimeMillis"]<=dwell["actualStartUptimeMillis"]<=dwell["actualEndUptimeMillis"]<=samples["back"]["actualUptimeMillis"]<=backs[index][0] and backs[index][0]-samples["back"]["actualUptimeMillis"]<=5000 and backs[index][1]==owner,"Actual continuous2.5s current provider proof and single Back order differs")
        hier=raw(d/(stem+"-hierarchy.txt"));require(hier.splitlines()[0]=="actual foreground package="+owner and re.search(r"(?m)^android\.widget\.FrameLayout .*bounds=\[0,0\]\[891,1980\]",hier),"Actual full native DocumentsUI root hierarchy differs")
        answer[letter]=dict(actualOwner=owner,actualSamples=dwell["actualSamples"],actualDurationMillis=dwell["actualEndUptimeMillis"]-dwell["actualStartUptimeMillis"],actualCaptureWindowSHA256=samples["capture"]["actualWindowDumpSHA256"],actualBeforeBackWindowSHA256=samples["back"]["actualWindowDumpSHA256"],actualAXWindowEnumerationAvailable=[samples[x]["actualAxEnumerationAvailable"] for x in ("capture","back")],actualBackUptime=backs[index][0])
    return answer
def captures(d,result):
    expected={"a-picker-documents":(result["actualAProvider"],()),
              "a-after-cancel-actual-editor":("com.grapsee.notes",(A[0],"Earlier A current writing")),
              "b-picker-documents":(result["actualBProvider"],()),
              "b-after-cancel-actual-warning":("com.grapsee.notes",(B[0],"The media recovery copy is kept. Later edits may need protection.")),
              "b-final-actual-desk":("com.grapsee.notes",(A[0],"Body preview is hidden."))}
    answer={}
    for name,(pkg,tokens) in expected.items():
        pic=d/(name+".png");hier=d/(name+"-hierarchy.txt");h=raw(hier);v=b(pic)
        require(h.splitlines()[0]=="actual foreground package="+pkg and "bounds=" in h and "enabled=" in h
                and all(x in h for x in tokens),"Actual native foreground/hierarchy differs "+name)
        answer[name]=dict(pngSHA256=digest(v),hierarchySHA256=digest(b(hier)),pixels=png_pixels(v,891,1980,True))
    return answer
def case(d,theme):
    guest=D.android_integrity.verify_case(d,theme,cases=CASES,avd_prefix="paper-android-active-recovery-media",stage_verifier=stage_proof)
    require(raw(d/"runner-status.txt").strip()==raw(d/"native-log-status.txt").strip()=="0","Actual complete observer/native status invalid")
    retry=D.verify_desk_external_retry(d,guest["guest"]);g=dict(guest["guest"],externalLauncherRetry=retry) if retry else guest["guest"]
    result,data,hs,rec=prove_records(d)
    return dict(passed=True,guest=g,native=guest["proof"],records=result,rawDigests=hs,observer=prove_host(d,g,guest["proof"]["process"],data,hs,rec,result),captures=captures(d,result),actualProviderFocus=prove_picker_focus(d,result,hs))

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
    ids=[x["records"][k] for x in passed for k in ("aDraftId","bDraftId")]
    if len(set(ids))!=len(ids):errors.append("Actual independent synthetic note owner reused")
    files={}
    for path in sorted(root.rglob("*")):
        if path.is_symlink():errors.append("Unsafe evidence symlink: "+str(path.relative_to(root)))
        elif path.is_file() and path.name!="receipt.json":
            h=hashlib.sha256()
            with path.open("rb") as stream:
                for block in iter(lambda:stream.read(1024*1024),b""):h.update(block)
            files[str(path.relative_to(root))]=h.hexdigest()
    return dict(format=1,revision=revision,platform="android",scope="actual-native-external-picker-cancel-protected-recovery",gatePassed=not errors,noncanonical=True,canonicalCredit=0,physicalDevice=False,processDeathClaimed=False,actualFixtureSetup="real native editor controls",filesPickerSelection=False,hostBuild=build,actualSource=source,cases=cases,errors=errors,rawFileSHA256=files)
if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("--evidence",type=Path,required=True);p.add_argument("--revision",required=True);a=p.parse_args();r=seal(a.evidence,a.revision)
    (a.evidence/"receipt.json").write_text(json.dumps(r,indent=2,sort_keys=True)+"\n")
    print(json.dumps(dict(gatePassed=r["gatePassed"],errors=r["errors"])))
    raise SystemExit(0 if r["gatePassed"] else 1)
