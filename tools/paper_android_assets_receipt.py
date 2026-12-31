#!/usr/bin/env python3
"""Actual Android authentic asset acceptance; independent original raw/native
scope proof, not reference fidelity or physical-device certification."""
from __future__ import annotations
import argparse,base64,hashlib,importlib.util,json,math,re,subprocess,sys
from pathlib import Path
from paper_d_offline_smoke_receipt import bounded,strict_json,png_pixels
from paper_draft_desk_receipt import verify_desk_external_retry

TOOL=Path(__file__).parent
spec=importlib.util.spec_from_file_location("paper_integrity",TOOL/"paper-android-integrity-receipt.py")
BASE=importlib.util.module_from_spec(spec);spec.loader.exec_module(BASE)
require=BASE.require;raw=BASE.raw;fields=BASE.fields;UUID=BASE.UUID;FOCUS=BASE.FOCUS
OWNER="com.grapsee.notes.PaperBatchCJourneyTest"
METHODS={"sticker":"testActualOrdinaryNoteStickerRoundtripAndExport","pack":"testActualAssetPackPortableArtworkJourney","appearance":"testActualFolderArtIconAndNoteCoverJourney"}
CASES={f"{t}-{kind}":(t,OWNER+"#"+m) for t in ("Light","Dark") for kind,m in METHODS.items()}
HEX=re.compile("[0-9a-f]{64}")
NOTE="00000000-0000-4000-8000-000000000002"
WINTER=("sheet:a2a698409759f5014234ed2f2cb39a2193c9f8c300b8f02f735e7265c6f51f12:r01c01","0809f7927318c12c1357b2d8224291ef38ed5e5eb3bbbbdab3a19fd541b51355",(220,216),"Snowboarding kitten")
MARINE=("sheet:4f46ffd77aff7d6e7139d3e991f4f76bdd6748b721e190a1fad425663b60527b:r01c01","6bb4d50b54dbb0543d0900aea55b86b82ac741009d4e1070fa52f6b9d6d43172",(227,208),"Clownfish and anemone")
PACK_STICKER=("sheet:44a2217105031f06680fe9cccf60995621ebcf43d7c4fc31c19bb769dde97835:r01c01","3cb35766076d41aed378f93499eab6f183a4d190db65821d4b8febb9b844ea4e",(119,121),"Starfish tide pool")
PACK_FOLDER=("sheet:44a2217105031f06680fe9cccf60995621ebcf43d7c4fc31c19bb769dde97835:r01c02","181d65d5ec80d6332a5dc4d23c95db6611202e5439aaabfc19cbeb0fe7d6002a",(116,120),"Crab tide pool")
FOLDER=("sheet:903aec28b86ec79efd0be145578dad8611fe5f23582605ca964817aaf67148f1:r01c01","6aa78202b11482b3a0e729df253382d95c6b8b52b628c0c9ed7ea5b1c5719b54")
COVER=("covers:cv-0168","86cbb6a24969fe3ef80c88427f714d5b2fc2119bd279ffef10f670b27cc49e85")
PACK_ID="qa-coastal-two-001";PACK_SHA="ad27408070a03ebfe754109f64200c3236896c0d7d3339fee58d9ce6d86b3e90";MANIFEST_SHA="9601cfdd8127cfd30272c3bf434e819d2da34504f832b123ec1464e71301cb33"
STAGES={
"sticker":["selected original sticker canceled exact writing and notebook unchanged","both original embedded sticker identities and exact source bytes",
"actual one multi-touch translation pinch rotation and exact Undo Redo","real accessible rotate remove and exact Undo Redo retained both identities",
"real Save durable exact ordinary note and prior version","actual Activity relaunch same reader and ordinary editor render both source artworks",
"genuine four system share exports and exact no notebook mutation"],
"pack":["actual corrupt pack selected native provider rejected with catalog notebook unchanged","actual exact valid pack selected native provider installed two verified art records",
"actual selected nonstarter sticker durable exact embedded source","actual selected nonstarter folder pending Cancel then Apply exact embedded source",
"actual pack removal Cancel and Confirm no change to portable notebook bytes","actual re-created Activity both portable sticker and folder artwork still render",
"both exact synthetic Downloads input records cleaned successfully"],
"appearance":["actual folder catalog selected artwork Cancel left pending appearance unchanged","actual existing folder pending art and icon Cancel exact notebook unchanged","actual folder Apply embedded selected original and persistent icon exact",
"actual re-open folder Remove artwork retains selected actual icon","actual obsolete cover chooser callbacks rejected after real catalogue return and Activity recreation","actual note cover pending selection Cancel exact note unchanged",
"actual note cover Apply Undo Redo Save exact embedded original","actual relaunch cover and explicit hide Remove Undo Redo durable"]
}
def b(p):return bounded(p,64*1024*1024)
def j(p):return strict_json(b(p))
def sha(data):return hashlib.sha256(data).hexdigest()
def exact_blob(encoded,digest,dims):
    require(isinstance(encoded,str) and isinstance(digest,str) and HEX.fullmatch(digest),"Invalid actual art data/digest")
    value=base64.b64decode(encoded,validate=True)
    require(base64.b64encode(value).decode()==encoded and sha(value)==digest,"Actual canonical art bytes differ")
    require(all(type(x) is int and 0<x<=768 for x in dims),"Actual art dimensions invalid")
    png_pixels(value,*dims)
    return value

def verify_guest(directory: Path, label: str):
    theme, method = CASES[label]
    request = fields(directory / "instrument-request.txt")
    require(request == {"method": method, "theme": theme}, "wrong actual native invocation")
    pre = fields(directory / "preflight.txt")
    post = fields(directory / "postflight.txt")
    require(pre == post, "actual guest changed during the test")
    require(set(pre) == {"avd", "serial", "pid", "bootId", "sdk", "boot", "size", "density", "font", "fingerprint", "night"},
            "incomplete actual guest fields")
    require(pre["avd"] == f"paper-android-assets-{label}" and pre["serial"] == "emulator-5556"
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
    require(raw(directory/"runner-status.txt").strip()=="0" and raw(directory/"native-private-before-status.txt").strip()=="0","Actual native runner/private initial proof failed")
    require(raw(directory/"native-log-status.txt").strip()=="0","Actual truthful native wrapper log status differs")
    retry=verify_desk_external_retry(directory,pre)
    return dict(pre,externalLauncherRetry=retry) if retry else pre

def stage_proof(d,theme,kind):
    lines=raw(d/"diagnostic-asset-native-stages.txt").splitlines()
    parsed=[re.fullmatch(r"(\d+) actual (.+)",x) for x in lines]
    require(parsed and all(parsed),"Actual native stage file invalid")
    times=[int(x.group(1)) for x in parsed];require(times[0]>0 and all(a<b for a,b in zip(times,times[1:])),"Actual native stage time order invalid")
    expected=[f"native asset theme {theme} family paper",*STAGES[kind]]
    require([x.group(2) for x in parsed]==expected,"Actual complete ordered native asset milestones differ")
    matches=[re.fullmatch(r"I/PaperAssetNative\(\s*(\d+)\): (.+)",line) for line in raw(d/"native-logcat.txt").splitlines()]
    matches=[m for m in matches if m]
    require(len(matches)==len(lines) and len({m.group(1) for m in matches})==1 and int(matches[0].group(1))>0 and [m.group(2) for m in matches]==lines,"Actual exact native logcat/stage file mismatch")
    return dict(process=int(matches[0].group(1)),milestones=expected)

def actual_target(x):
    expected={"actualNodeId","actualWidthPx","actualHeightPx","actualSemanticWidthPx","actualSemanticHeightPx","actualDensity","actualEnabled"}
    require(isinstance(x,dict) and set(x)==expected and type(x["actualNodeId"]) is int and x["actualNodeId"]>0 and x["actualEnabled"] is True and x["actualDensity"]==2.25,"Actual native target identity/density/enabled proof invalid")
    require(all(type(x[k]) in (float,int) and math.isfinite(x[k]) and x[k]>0 for k in expected if k not in ("actualNodeId","actualEnabled","actualDensity")),"Actual target bounds invalid")
    require(x["actualWidthPx"]>=x["actualSemanticWidthPx"]-1 and x["actualHeightPx"]>=x["actualSemanticHeightPx"]-1 and x["actualWidthPx"]/2.25>=47.98 and x["actualHeightPx"]/2.25>=47.98,"Actual native target is not complete full48")
    return dict(node=x["actualNodeId"],widthDp=x["actualWidthPx"]/2.25,heightDp=x["actualHeightPx"]/2.25)

def actual_sticker_query(d,count):
    rows=j(d/"diagnostic-asset-sticker-command-query.json")
    require(isinstance(rows,list) and len(rows)==count,"Actual native command search count differs")
    out=[]
    for x in rows:
        require(set(x)=={"actualSearch","actualResult","actualQueryTarget","actualResultTarget","actualStickerPickerPresent","actualRootImeObservedAndDismissed","actualDraftAndNotebookUnchangedWhileTyping"} and x["actualSearch"]=="Sticker" and x["actualResult"]=="Stickers" and x["actualStickerPickerPresent"] is True and x["actualRootImeObservedAndDismissed"] is True and x["actualDraftAndNotebookUnchangedWhileTyping"] is True,"Actual native filtered query/result/picker differs")
        q=actual_target(x["actualQueryTarget"]);result=actual_target(x["actualResultTarget"])
        require(q["node"]!=result["node"],"Actual input and filtered result are not distinct")
        out.append(dict(query=q,result=result))
    return out

def actual_cover_browse(d):
    x=j(d/"diagnostic-asset-cover-list-browse.json")
    keys={"actualOwningCoverList","actualPhysicalSwipes","actualBrowseTarget","actualCoverPickerPresent",
          "actualNativeScreenBounds","actualNativeWindowBounds","actualSafeDisplayBounds","actualPhysicalDisplayBounds"}
    require(set(x)==keys and x["actualOwningCoverList"] is True and x["actualCoverPickerPresent"] is True
            and type(x["actualPhysicalSwipes"]) is int and 1<=x["actualPhysicalSwipes"]<=16,
            "Actual owned cover-list gesture/Browse proof differs")
    def rect(k):
        v=x[k];require(isinstance(v,list) and len(v)==4 and all(type(n) is int for n in v) and v[0]<v[2] and v[1]<v[3],"Malformed actual "+k)
        return v
    bounds,window,safe,display=[rect(k) for k in ("actualNativeScreenBounds","actualNativeWindowBounds","actualSafeDisplayBounds","actualPhysicalDisplayBounds")]
    def contains(a,b):return a[0]<=b[0] and a[1]<=b[1] and a[2]>=b[2] and a[3]>=b[3]
    target=actual_target(x["actualBrowseTarget"])
    require(display==[0,0,891,1980] and contains(display,window) and contains(display,safe) and contains(window,bounds) and contains(safe,bounds)
            and (bounds[2]-bounds[0])/2.25>=47.98 and (bounds[3]-bounds[1])/2.25>=47.98
            and abs(bounds[2]-bounds[0]-x["actualBrowseTarget"]["actualWidthPx"])<=2
            and abs(bounds[3]-bounds[1]-x["actualBrowseTarget"]["actualHeightPx"])<=2,
            "Actual full48 Browse physical bounds clipped outside real window/safe display")
    stem="diagnostic-system-actual-cover-list-browse-target";h=raw(d/(stem+".txt"));pic=b(d/(stem+".png"))
    require(h.startswith("NONCANONICAL genuine native system window.\nPackage=com.grapsee.notes\n"),"Actual Browse foreground native window missing")
    lines=h.splitlines();indices=[i for i,line in enumerate(lines) if "text=Browse more notebook covers desc=" in line and "visible=true" in line]
    require(len(indices)==1,"Actual visible exact Browse label missing or ambiguous")
    label=lines[indices[0]];indent=len(label)-len(label.lstrip());match=False
    btxt=f"bounds=[{bounds[0]},{bounds[1]}][{bounds[2]},{bounds[3]}]"
    for line in reversed(lines[:indices[0]]):
        depth=len(line)-len(line.lstrip())
        if depth>=indent:continue
        if btxt in line and "visible=true" in line and "clickable=true" in line:match=True;break
        indent=depth
    require(match,"Actual native clickable ancestor does not match measured full physical Browse")
    return dict(physicalSwipes=x["actualPhysicalSwipes"],browse=target,physicalBounds=bounds,nativeWindow=window,
                safeDisplay=safe,display=display,actualHierarchySHA256=sha(b(d/(stem+".txt"))),
                actualPNGSHA256=sha(pic),actualPixels=png_pixels(pic,891,1980,True))

def actual_appearance_query(d):
    rows=j(d/"diagnostic-asset-appearance-search.json")
    expected=[("folder","Paraglider over hills","sheet:903aec28b86ec79efd0be145578dad8611fe5f23582605ca964817aaf67148f1:r01c01")]*3+[("cover","Winter fir tree with snow","covers:cv-0168")]*2
    require(isinstance(rows,list) and len(rows)==len(expected),"Actual five appearance catalogue searches missing")
    answer=[]
    keys={"actualRole","actualQuery","actualCatalogueId","actualQueryTarget","actualResultTarget","actualRootImeBeforeInput",
          "actualFocusedBeforeInput","actualReplacementCount","actualTextBeforeBack","actualRootImeBeforeBack","actualBackSent",
          "actualTextAfterBack","actualCurrentOwnerAndDraftAndRawNotebookUnchanged"}
    for x,(role,query,ident) in zip(rows,expected):
        require(set(x)==keys and x["actualRole"]==role and x["actualQuery"]==query and x["actualCatalogueId"]==ident
                and x["actualRootImeBeforeInput"] is True and x["actualFocusedBeforeInput"] is True
                and type(x["actualReplacementCount"]) is int and x["actualReplacementCount"]==1
                and x["actualTextBeforeBack"]==x["actualTextAfterBack"]==query
                and type(x["actualRootImeBeforeBack"]) is bool and type(x["actualBackSent"]) is bool
                and x["actualBackSent"]==x["actualRootImeBeforeBack"]
                and x["actualCurrentOwnerAndDraftAndRawNotebookUnchanged"] is True,
                "Actual current catalogue one native query/IME/owner/raw proof differs")
        q,res=actual_target(x["actualQueryTarget"]),actual_target(x["actualResultTarget"])
        require(q["node"]!=res["node"],"Actual current search and result native identity collide")
        answer.append(dict(role=role,query=query,catalogueId=ident,queryTarget=q,resultTarget=res,actualOneReplacement=True,actualBackSent=x["actualBackSent"]))
    return answer

PACK_PREFIX=["RESULT_ACCEPTED","METADATA_QUERY","EXTENSION_ACCEPTED","STREAM_OPENED",
 "STORE_MAGIC","STORE_MANIFEST_LENGTH","STORE_MANIFEST_BYTES","STORE_MANIFEST_VALIDATION","STORE_CURRENT_CATALOG",
 "STORE_STORAGE_PREPARATION","STORE_STORAGE_ROOT_READY","STORE_STORAGE_CLEANUP_COMPLETE","STORE_STORAGE_AVAILABLE_BYTES","STORE_STORAGE_SPACE_VALIDATED","STORE_STAGING_DIRECTORY"]
PAYLOAD=["STORE_PAYLOAD_READ","STORE_PAYLOAD_VALIDATION","STORE_PAYLOAD_WRITE"]
PACK_CORRUPT=PACK_PREFIX+PAYLOAD+PAYLOAD[:2]+["STORE_STAGING_CLEANUP","FAILED PAYLOAD_VALIDATION IO"]
PACK_VALID=PACK_PREFIX+PAYLOAD*2+["STORE_TRAILING_BYTES","STORE_MANIFEST_WRITE","STORE_ATOMIC_COMMIT","STORE_COMMITTED","REFRESH_STARTED","CURRENT_RECEIPT_CONFIRMED"]

def actual_pack_storage(d,native_process):
    x=j(d/"diagnostic-asset-pack-private-storage-capacity.json")
    require(set(x)=={"actualSdk","actualPrivateDirectory","actualJavaGetFileStoreSecurityException","actualStatFsAvailableBytes"} and x["actualSdk"]==35 and x["actualPrivateDirectory"] is True and x["actualJavaGetFileStoreSecurityException"] is True and type(x["actualStatFsAvailableBytes"]) is int and x["actualStatFsAvailableBytes"]>63463+65536,"Actual API35 private storage diagnosis/capacity absent")
    pattern=re.compile(r"I/PaperAssetPackDebug\(\s*(\d+)\): request=(\d+) step=(\d+) (.+)")
    lines=raw(d/"asset-pack-debug-logcat.txt").splitlines();rows=[pattern.fullmatch(l) for l in lines if l.startswith("I/PaperAssetPackDebug")]
    require(rows and all(rows) and all(int(m.group(1))==native_process for m in rows),"Actual fixed install trace not linked to same native process")
    require([int(m.group(3)) for m in rows]==list(range(1,len(rows)+1)),"Actual install diagnostics missing/repeated/out of order")
    expected=[(1,x) for x in PACK_CORRUPT]+[(2,x) for x in PACK_VALID]
    require([(int(m.group(2)),m.group(4)) for m in rows]==expected,"Actual corrupt payload rejection versus valid atomic install/current receipt not proved")
    return dict(storage=x,corrupt=PACK_CORRUPT,valid=PACK_VALID,process=native_process)

def keyed(rows,what):
    require(isinstance(rows,list) and all(isinstance(x,dict) and isinstance(x.get("id"),str) for x in rows),"Actual invalid "+what)
    result={x["id"]:x for x in rows};require(len(result)==len(rows),"Actual duplicate "+what)
    return result

def notebook(data):
    x=strict_json(data)
    require(isinstance(x,dict) and type(x.get("version")) is int and x["version"] in (9,10,11),"Wrong actual native notebook schema")
    notes=keyed(x.get("notes"),"notes");folders=keyed(x.get("folders"),"folders")
    require(len(notes)==17 and NOTE in notes and "work" in folders,"Actual exact fixture note/folder scope invalid")
    table=x.get("stickerAssets",{})
    require(isinstance(table,dict) and ("stickerAssets" not in x or bool(table) and x["version"]==11),"Invalid actual portable sticker table")
    decoded={}
    for digest,row in table.items():
        require(isinstance(row,dict) and set(row)=={"data","pixelWidth","pixelHeight"},"Invalid actual deduplicated sticker payload")
        decoded[digest]=exact_blob(row["data"],digest,(row["pixelWidth"],row["pixelHeight"]))
    used=set()
    for n in list(notes.values())+[r["note"] for r in x.get("revisions",[])]+[r["note"] for r in x.get("deletedNotes",[])]:
        items=n.get("stickerPlacements",[])
        require(isinstance(items,list) and ("stickerPlacements" not in n or 1<=len(items)<=64),"Actual sparse placement list invalid")
        require(len(keyed(items,"placement IDs"))==len(items),"Actual duplicate placement")
        for p in items:
            require(set(p)=={"id","art","centerX","centerY","width","rotationDegrees"} and UUID.fullmatch(p["id"]),"Actual malformed portable placement")
            a=p["art"]
            require(set(a)=={"catalogId","title","sha256","pixelWidth","pixelHeight"} and a["sha256"] in table,"Actual missing or inline notebook sticker payload")
            payload=table[a["sha256"]];require((a["pixelWidth"],a["pixelHeight"])==(payload["pixelWidth"],payload["pixelHeight"]),"Actual sticker payload dimensions differ")
            used.add(a["sha256"])
    require(used==set(table),"Actual missing/orphan portable sticker payload")
    return x,notes,folders,table

def materialize(note,table):
    result=[]
    for p in note.get("stickerPlacements",[]):
        a=dict(p["art"]);a["data"]=table[a["sha256"]]["data"]
        result.append(dict(p,art=a))
    return result

def unchanged(a,b,ignore=()):
    keys=set(a)|set(b)
    require(all(a.get(k)==b.get(k) for k in keys if k not in set(ignore)),"Actual unexpected persisted metadata change")

def same_writing(before,after,cover=False):
    exceptions={"updatedAt","viewedAt","committedDraftId","stickerPlacements"}
    if cover:exceptions.update(("artIndex","paperCoverIndex","customCover","hideCover"))
    unchanged(before,after,exceptions)

def prior_version(book,note):
    require(any(r.get("note")==note for r in book.get("revisions",[])),"Actual exact prior note history missing")

def source_placement(p,expected,source):
    identity,digest,dims,title=expected
    a=p["art"]
    require(a.get("catalogId")==identity and a.get("sha256")==digest and a.get("title")==title and (a.get("pixelWidth"),a.get("pixelHeight"))==dims,"Actual placement art identity differs")
    require(exact_blob(a["data"],digest,dims)==source,"Actual exact embedded source art differs")
    require(UUID.fullmatch(p["id"]) and all(type(p.get(k)) in (float,int) and math.isfinite(p[k]) for k in ("centerX","centerY","width","rotationDegrees")),"Actual normalized placement identity/geometry invalid")

def capture(d,stem,prefix=None):
    pic=d/(stem+".png");txt=d/(stem+".txt")
    text=raw(txt)
    if prefix:require(prefix in text,"Actual native hierarchy owner/route absent")
    data=b(pic);pixels=png_pixels(data,891,1980,True)
    return dict(pngSHA256=sha(data),hierarchySHA256=sha(b(txt)),pixels=pixels)

def app_capture(d,stem):
    return capture(d,"diagnostic-system-"+stem,"Package=com.grapsee.notes")

def compare_final(d,name):
    result=b(d/name);require(result==b(d/"host-final-notebook.json"),"Actual host independent private final notebook differs")
    return result

def sticker(d):
    before=notebook(b(d/"diagnostic-sticker-notebook-before.json"))
    saved=notebook(b(d/"diagnostic-sticker-notebook-saved.json"))
    final=notebook(compare_final(d,"diagnostic-sticker-notebook-final.json"))
    original=before[1][NOTE];current=saved[1][NOTE]
    require(not original.get("stickerPlacements"),"Actual original note already had decorations")
    same_writing(original,current);prior_version(saved[0],original)
    require(all(before[1][i]==saved[1][i] for i in before[1] if i!=NOTE) and before[2]==saved[2],"Actual unrelated notes/folders changed")
    unchanged(before[0],saved[0],("version","notes","revisions","stickerAssets"))
    unchanged(saved[0],final[0],("notes",));require(all(saved[1][i]==final[1][i] for i in saved[1] if i!=NOTE),"Unrelated notes changed after relaunch")
    unchanged(current,final[1][NOTE],("viewedAt",))
    inserted=j(d/"diagnostic-sticker-placement-inserted.json");transformed=j(d/"diagnostic-sticker-placement-transformed.json");last=j(d/"diagnostic-sticker-placement-final.json")
    require(all(isinstance(x,list) and len(x)==2 for x in (inserted,transformed,last)),"Actual exactly two placement records required")
    for rows in (inserted,transformed,last):
        source_placement(rows[0],WINTER,b(d/"diagnostic-sticker-winter-source.png"))
        source_placement(rows[1],MARINE,b(d/"diagnostic-sticker-marine-source.png"))
    require(inserted[0]["id"]==transformed[0]["id"]==last[0]["id"] and inserted[1]==transformed[1]==last[1] and inserted[0]["art"]==transformed[0]["art"]==last[0]["art"],"Actual unrelated placement or source changed")
    require(transformed[0]["centerX"]>inserted[0]["centerX"] and transformed[0]["width"]>inserted[0]["width"] and transformed[0]["rotationDegrees"]>inserted[0]["rotationDegrees"] and abs(last[0]["rotationDegrees"]-transformed[0]["rotationDegrees"]-15)<1e-8,"Actual simultaneous transform and accessible rotation not proved")
    unchanged(transformed[0],last[0],("rotationDegrees","centerX","centerY","width"))
    require(materialize(current,saved[3])==last==materialize(final[1][NOTE],final[3]),"Actual durable deduplicated placements differ from native originals")
    require(set(saved[3])=={WINTER[1],MARINE[1]},"Actual durable source payload table not exact unique set")
    export=j(d/"diagnostic-sticker-export-manifest.json");require(isinstance(export,list) and len(export)==4,"Actual four unique export outputs missing")
    expected={"diagnostic-export-Sticker-QA."+ext for ext in ("pdf","png","txt","md")}
    require({x["name"] for x in export}==expected,"Actual export names/methods wrong")
    for item in export:
        data=b(d/item["name"]);require(sha(data)==item["sha256"] and len(data)==item["bytes"],"Actual export byte digest differs")
        if item["name"].endswith((".txt",".md")):
            text=data.decode("utf-8")
            require(all(x in text for x in ("Snowboarding kitten","Clownfish and anemone","PDF or PNG","artwork not embedded in "+("text" if item["name"].endswith(".txt") else "Markdown"))),"Actual format-specific truthful omission missing")
    # Run only the real emitted files; helper's synthetic self-test is separate.
    result=d/"actual-sticker-export-pixels.json"
    require(not result.exists(),"Refuse overwrite of existing actual pixel evidence")
    subprocess.run([sys.executable,str(TOOL/"verify-native-sticker-export-pixels.py"),"--evidence-dir",str(d),"--output",str(result)],check=True,stdout=subprocess.DEVNULL)
    pixels=j(result);require(pixels.get("passed") is True and pixels.get("expectedSourceCount")==2 and pixels.get("png",{}).get("passed") is True and pixels.get("pdf",{}).get("passed") is True,"Independent actual PDF/PNG source and geometry marker gate failed")
    captions=("selected-before-cancel","cancel-unchanged","winter-inserted","actual-transform","one-gesture-undo-redo","actual-removed","actual-reader-relaunch-0","actual-reader-relaunch-1","actual-editor-reopen-0","actual-editor-reopen-1")
    captures={}
    for name in captions:
        pic=d/f"diagnostic-sticker-{name}.png";hier=d/f"diagnostic-sticker-{name}-hierarchy.txt"
        text=raw(hier);require("SemanticsNode" in text or "Node #" in text,"Actual native Compose hierarchy missing")
        if "reader-relaunch" in name or "editor-reopen" in name:
            item=last[int(name[-1])]
            require("paper-note-sticker-image-"+item["id"] in text,"Actual corresponding rendered exact artwork absent")
        data=b(pic);captures[name]=dict(pngSHA256=sha(data),hierarchySHA256=sha(b(hier)),pixels=png_pixels(data,891,1980,True))
    return dict(savedSourceHashes=sorted(saved[3]),noteID=NOTE,nativePlacements=last,exportSHA={x["name"]:x["sha256"] for x in export},actualPixelProof=pixels,captures=captures)

def pack_data(data):
    require(len(data)==63463 and sha(data)==PACK_SHA,"Actual authorized tiny pack bytes differ")
    magic=b"GRAPSEE-PAPER-PACK\n";require(data.startswith(magic),"Actual pack magic")
    import struct
    n=struct.unpack_from(">I",data,len(magic))[0];offset=len(magic)+4
    manifest=data[offset:offset+n];require(sha(manifest)==MANIFEST_SHA,"Actual pack manifest digest wrong")
    m=strict_json(manifest);require(m.get("packId")==PACK_ID and m.get("format")=="grapsee-paper-asset-catalog" and m.get("version")==1 and len(m.get("entries",[]))==2,"Actual exact two original pack entries missing")
    offset+=n;images={}
    for entry,expect in zip(m["entries"],(PACK_STICKER,PACK_FOLDER)):
        id,digest,dims,name=expect
        require(entry.get("id")==id and entry.get("sha256")==digest and entry.get("title")==name and (entry.get("width"),entry.get("height"))==dims and set(entry["roles"])=={"folder","sticker"},"Actual supplied pack item identity differs")
        image=data[offset:offset+entry["byteCount"]];offset+=len(image)
        require(len(image)==entry["byteCount"] and sha(image)==digest,"Actual pack original item bytes differ")
        png_pixels(image,*dims);images[id]=image
    require(offset==len(data),"Actual pack trailing or missing bytes")
    return images

def exact_folder_art(folder,expected_id,expected_sha,image):
    c=folder.get("customCover")
    require(isinstance(c,dict) and folder.get("catalogArtworkID")==expected_id and folder.get("catalogArtworkSHA256")==expected_sha and folder.get("paperIllustration") is None and folder.get("cover")==-1,"Actual typed full folder appearance missing")
    require(c.get("mime")=="image/png" and exact_blob(c["data"],expected_sha,(c["width"],c["height"]))==image,"Actual embedded folder PNG is not exact selected source")

def pack(d):
    source=b(d/"diagnostic-asset-pack-real-input.gpaperpack");images=pack_data(source)
    require(source==b(TOOL.parent/"android/app/src/androidTest/assets/paper-qa-coastal-two.gpaperpack"),"Actual selected source differs from exact compiled authorized fixture")
    require(raw(d/"diagnostic-asset-pack-invalid-input.sha256").strip()==sha(source[:-1]+bytes([source[-1]^1])),"Actual intentional corrupt input differs")
    proof=j(d/"diagnostic-asset-pack-portability.json")
    require(proof.get("packId")==PACK_ID and proof.get("packSHA256")==PACK_SHA and proof.get("manifestSHA256")==MANIFEST_SHA and proof.get("installedEntries")==2 and proof.get("removed") is True and proof.get("noteId")==NOTE and proof.get("folderId")=="work" and proof.get("stickerCatalogID")==PACK_STICKER[0] and proof.get("stickerSHA256")==PACK_STICKER[1] and proof.get("folderCatalogID")==PACK_FOLDER[0] and proof.get("folderSHA256")==PACK_FOLDER[1],"Actual portables and pack ownership proof missing")
    require(raw(d/"host-pack-absent-status.txt").strip()=="0","Actual independent deleted pack directory absence not proved")
    prior=notebook(b(d/"diagnostic-asset-pack-notebook-before-install.json"))
    saved_bytes=b(d/"diagnostic-asset-pack-notebook-before-remove.json")
    require(saved_bytes==b(d/"diagnostic-asset-pack-notebook-after-remove.json"),"Actual pack removal mutated notebook bytes")
    saved=notebook(saved_bytes)
    final=notebook(compare_final(d,"diagnostic-asset-pack-notebook-relaunch.json"))
    placed=materialize(saved[1][NOTE],saved[3]);require(len(placed)==1 and placed[0]["id"]==proof.get("stickerId"),"Actual one exact durable external pack sticker missing")
    source_placement(placed[0],PACK_STICKER,b(d/"diagnostic-asset-pack-sticker-source.png"))
    require(images[PACK_STICKER[0]]==b(d/"diagnostic-asset-pack-sticker-source.png"),"Actual portable sticker differs from original selected file")
    require(set(saved[3])=={PACK_STICKER[1]} and materialize(final[1][NOTE],final[3])==placed,"Actual portable sticker lost after removal/relaunch")
    folder=saved[2]["work"]
    require(images[PACK_FOLDER[0]]==b(d/"diagnostic-asset-pack-folder-source.png"),"Actual portable folder differs from original selected file")
    exact_folder_art(folder,PACK_FOLDER[0],PACK_FOLDER[1],images[PACK_FOLDER[0]])
    require(final[2]["work"]==folder and final[2]==saved[2],"Actual portable folder changed after removal")
    same_writing(prior[1][NOTE],saved[1][NOTE]);prior_version(saved[0],prior[1][NOTE])
    require(all(prior[1][i]==saved[1][i]==final[1][i] for i in prior[1] if i!=NOTE) and all(prior[2][i]==saved[2][i] for i in prior[2] if i!="work"),"Actual unrelated fixture records changed")
    unchanged(prior[2]["work"],folder,("cover","paperIllustration","customCover","catalogArtworkID","catalogArtworkSHA256"))
    unchanged(prior[0],saved[0],("version","notes","folders","revisions","stickerAssets"))
    unchanged(saved[0],final[0],("notes",));unchanged(saved[1][NOTE],final[1][NOTE],("viewedAt",))
    stages=raw(d/"diagnostic-live-stages.txt")
    namepattern=r"GrapseePaperPack-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.]gpaperpack"
    inputs=re.findall(r"(?m)^\d+ actual stage=asset-pack-real-input-("+namepattern+r")-([0-9a-f]{64})$",stages)
    require(len(inputs)==2 and inputs[0][1]==sha(source[:-1]+bytes([source[-1]^1])) and inputs[1][1]==PACK_SHA and inputs[0][0]!=inputs[1][0],"Actual two unique native Downloads real input provenance missing")
    clicked=re.findall(r"(?m)^\d+ actual stage=asset-pack-exact-native-file-click-("+namepattern+r")$",stages)
    cleaned=re.findall(r"(?m)^\d+ actual stage=asset-pack-synthetic-input-deleted-("+namepattern+r")$",stages)
    require(clicked==cleaned==[x[0] for x in inputs],"Actual one native selection and exact cleanup per input not proved")
    captures={}
    for name in clicked:
        stem="diagnostic-system-asset-pack-input-"+name.replace(".","-")
        text=raw(d/(stem+".txt"))
        require(re.search(r"(?m)^Package=com[.](?:google[.]android|android)[.]documentsui$",text) and name in text and "/item_root" in text,"Actual OS file picker full hierarchy exact filename missing")
        captures[name]=capture(d,stem,"NONCANONICAL genuine native system window.")
    for name in ("asset-pack-invalid-rejected","asset-pack-installed","asset-pack-removed","asset-pack-portable-reader-relaunch","asset-pack-portable-folder-relaunch"):
        captures[name]=app_capture(d,name)
    return dict(packSHA256=PACK_SHA,manifestSHA256=MANIFEST_SHA,selectedNativeInputs=clicked,portableSticker=PACK_STICKER[1],portableFolder=PACK_FOLDER[1],notebookStableOnPackRemovalSHA256=sha(saved_bytes),captures=captures)

def actual_loaded_cover_preview(d):
    path=d/"diagnostic-catalog-cover-preview-second-loaded.json";v=j(path)
    require(set(v)=={"actualCount","actualNodes","actualRootPackage","actualDraftId","actualCandidateRevision","actualCandidateSHA256"} and type(v["actualCount"]) is int and v["actualCount"]==1 and v["actualRootPackage"]=="com.grapsee.notes" and isinstance(v["actualDraftId"],str) and re.fullmatch(r"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}",v["actualDraftId"]) and type(v["actualCandidateRevision"]) is int and v["actualCandidateRevision"]>0 and v["actualCandidateSHA256"]==COVER[1],"Actual current selected single cover preview/draft/source proof invalid")
    require(isinstance(v["actualNodes"],list) and len(v["actualNodes"])==1,"Actual unique native loaded image absent");n=v["actualNodes"][0]
    require(set(n)=={"actualNodeId","actualBoundsInRoot","actualBoundsInWindow","actualSemanticWidth","actualSemanticHeight","actualDisplayed","actualContentDescription"} and type(n["actualNodeId"]) is int and n["actualNodeId"]>0 and n["actualDisplayed"] is True and n["actualContentDescription"]==["Chosen photo"] and all(type(n[k]) is int and n[k]>0 for k in ("actualSemanticWidth","actualSemanticHeight")),"Actual loaded native Image identity or description differs")
    rect=r"Rect[.]fromLTRB\((-?[0-9]+(?:[.][0-9]+)?),\s*(-?[0-9]+(?:[.][0-9]+)?),\s*(-?[0-9]+(?:[.][0-9]+)?),\s*(-?[0-9]+(?:[.][0-9]+)?)\)"
    for key in ("actualBoundsInRoot","actualBoundsInWindow"):
        m=re.fullmatch(rect,n[key]);require(m,"Actual semantic loaded preview bounds absent");x,y,w,h=map(float,m.groups());require(w-x>=n["actualSemanticWidth"]-1 and h-y>=n["actualSemanticHeight"]-1,"Actual loaded cover preview bounds clipped")
    name="catalog-cover-second-loaded";hier=raw(d/("diagnostic-system-"+name+".txt"));pending=raw(d/"diagnostic-system-catalog-cover-pending.txt")
    require("Could not apply this cover. Your choices are kept." not in hier and "Could not apply this cover. Your choices are kept." not in pending,"Actual obsolete cover callback published false current error")
    matches=[m for row in hier.splitlines() if (m:=re.search(r" desc=Chosen photo bounds=\[(\d+),(\d+)\]\[(\d+),(\d+)\] visible=true(?: |$)",row))]
    require(len(matches)==1,"Actual unique visible native Chosen photo hierarchy absent");x,y,right,bottom=map(int,matches[0].groups());require(0<=x<right<=891 and 0<=y<bottom<=1980 and abs((right-x)-n["actualSemanticWidth"])<=2 and abs((bottom-y)-n["actualSemanticHeight"])<=2,"Actual physical loaded native photo clipped/size mismatch")
    return dict(actualNativeNode=n["actualNodeId"],actualCandidateRevision=v["actualCandidateRevision"],actualSourceSHA256=v["actualCandidateSHA256"],actualPhysicalBounds=[x,y,right,bottom],actualDiagnosticSHA256=sha(b(path)),capture=app_capture(d,name))

def appearance(d):
    expected=j(d/"diagnostic-catalog-appearance-integrity.json")
    require(expected.get("folderId")=="work" and expected.get("folderArtID")==FOLDER[0] and expected.get("folderSHA256")==FOLDER[1] and type(expected.get("folderIcon")) is int and 0<=expected["folderIcon"]<=13 and expected.get("noteId")==NOTE and expected.get("coverArtID")==COVER[0] and expected.get("coverSHA256")==COVER[1] and expected.get("coverHidden") is True and expected.get("folderArtworkRemoved") is True,"Actual precise folder/cover/note identities missing")
    folder_before=notebook(b(d/"diagnostic-catalog-folder-before.json"))
    folder_applied=notebook(b(d/"diagnostic-catalog-folder-applied.json"))
    folder_removed=notebook(b(d/"diagnostic-catalog-folder-removed.json"))
    old=folder_before[2]["work"];selected=folder_applied[2]["work"];removed=folder_removed[2]["work"]
    image=b(d/"diagnostic-catalog-folder-source.png")
    require(sha(image)==FOLDER[1] and selected["icon"]==expected["folderIcon"] and old["icon"]!=selected["icon"],"Actual original folder art/changed icon differs")
    exact_folder_art(selected,FOLDER[0],FOLDER[1],image)
    unchanged(old,selected,("icon","cover","paperIllustration","customCover","catalogArtworkID","catalogArtworkSHA256"))
    require(removed.get("catalogArtworkID") is None and removed.get("catalogArtworkSHA256") is None and removed.get("customCover") is None and removed.get("paperIllustration")==-1 and removed.get("cover")==-1 and removed.get("icon")==selected["icon"],"Actual explicit art Remove and retained chosen icon failed")
    unchanged(selected,removed,("cover","paperIllustration","customCover","catalogArtworkID","catalogArtworkSHA256"))
    for current in (folder_applied,folder_removed):
        require(folder_before[1]==current[1] and all(folder_before[2][i]==current[2][i] for i in folder_before[2] if i!="work"),"Actual folder appearance changed unrelated records")
        unchanged(folder_before[0],current[0],("version","folders"))
    before=notebook(b(d/"diagnostic-catalog-cover-before.json"))
    applied=notebook(b(d/"diagnostic-catalog-cover-applied.json"))
    final=notebook(compare_final(d,"diagnostic-catalog-cover-removed.json"))
    source=b(d/"diagnostic-catalog-cover-source.png");require(sha(source)==COVER[1],"Actual exact cover PNG source digest differs")
    new=applied[1][NOTE];oldnote=before[1][NOTE];cover=new.get("customCover")
    require(isinstance(cover,dict) and cover.get("mime")=="image/png" and (cover.get("width"),cover.get("height"))==(691,768) and exact_blob(cover["data"],COVER[1],(691,768))==source,"Actual exact selected portable notebook cover not preserved")
    same_writing(oldnote,new,True);prior_version(applied[0],oldnote)
    hidden=final[1][NOTE]
    require(hidden.get("hideCover") is True and hidden.get("customCover") is None and hidden.get("artIndex") is None and hidden.get("paperCoverIndex") is None,"Actual explicit note cover removal/hide not durable")
    same_writing(oldnote,hidden,True)
    require(any(r.get("note",{}).get("customCover")==cover for r in final[0].get("revisions",[])),"Actual previous original cover revision not retained")
    require(before[2]==applied[2]==final[2]==folder_removed[2] and all(before[1][i]==applied[1][i]==final[1][i] for i in before[1] if i!=NOTE),"Actual unrelated note/folder records changed")
    unchanged(before[0],applied[0],("version","notes","revisions"));unchanged(applied[0],final[0],("version","notes","revisions"))
    captures={name:app_capture(d,name) for name in ("catalog-folder-pending","catalog-folder-applied","catalog-folder-icon-after-remove","catalog-cover-pending","catalog-cover-reader-relaunch")}
    return dict(folderArtSHA256=FOLDER[1],folderIcon=expected["folderIcon"],coverArtSHA256=COVER[1],noteId=NOTE,captures=captures)

def build_proof(root,revision):
    host=BASE.verify_build(root,revision)
    def src(name):return j(root/name)
    source=src("source-manifest-before.json")
    require(source==src("source-manifest-after.json") and source.get("revision")==revision and source.get("platform")=="android","Actual tracked source bytes differ from build revision")
    files=source.get("files")
    required={"android/app/src/androidTest/java/com/grapsee/notes/PaperBatchCJourneyTest.kt","android/app/src/androidTest/assets/paper-qa-coastal-two.gpaperpack",
        "android/app/src/main/assets/paper_asset_catalog/starter/manifest.json","tools/paper_android_assets_receipt.py","tools/verify-native-sticker-export-pixels.py",".github/workflows/paper-android-assets-evidence.yml"}
    require(isinstance(files,dict) and len(files)>400 and required<=set(files),"Actual complete platform source/fixtures missing")
    require(files["android/app/src/androidTest/assets/paper-qa-coastal-two.gpaperpack"]["sha256"]==PACK_SHA,"Actual compiled authorized fixture source mismatch")
    for path,row in files.items():
        require(path.startswith(("android/","tools/")) or path==".github/workflows/paper-android-assets-evidence.yml","Actual out-of-scope source path")
        require(not Path(path).is_absolute() and ".." not in Path(path).parts and set(row)=={"blob","sha256","bytes","mode"} and re.fullmatch(r"[0-9a-f]{40}",row["blob"]) and HEX.fullmatch(row["sha256"]) and type(row["bytes"]) is int and row["bytes"]>=0 and row["mode"] in ("100644","100755"),"Actual source manifest malformed")
    synthetic=j(root/"pixel-verifier-synthetic-self-test.json")
    require(synthetic.get("passed") is True and "synthetic" in json.dumps(synthetic).lower(),"Independent explicit synthetic export checker self-test missing")
    require("numpy==2.3.5" in raw(root/"pixel-verifier-packages.txt") and "pillow==13.0.0" in raw(root/"pixel-verifier-packages.txt").lower() and "pdftoppm" in raw(root/"pdf-renderer-version.txt"),"Actual independent checker tool version missing")
    return dict(hostTests=host,sourceCount=len(files),sourceManifestSHA256=sha(b(root/"source-manifest-before.json")))

def seal(root,revision,appearance_only=False):
    errors=[]
    try:build=build_proof(root,revision)
    except Exception as e:build=None;errors.append("build: "+str(e))
    cases={}
    selected={k:v for k,v in CASES.items() if not appearance_only or k.endswith("-appearance")}
    for name,(theme,_) in selected.items():
        try:
            require(build is not None,"Actual complete build evidence missing")
            d=root/"raw"/name;kind=name.split("-")[1];g=verify_guest(d,name)
            native=stage_proof(d,theme,kind)
            label={"sticker":"ordinary-sticker-functional","pack":"asset-pack-portability","appearance":"catalog-appearance"}[kind]
            proof=raw(d/f"diagnostic-{label}-proof.txt")
            require(proof.startswith("NONCANONICAL real native functional evidence\n"),"Actual native proof file missing")
            result={"sticker":sticker,"pack":pack,"appearance":appearance}[kind](d)
            if kind in ("sticker","pack"):result["actualFilteredStickerCommand"]=actual_sticker_query(d,2 if kind=="sticker" else 1)
            if kind=="pack":result["actualPrivateStorageAndInstallTrace"]=actual_pack_storage(d,native["process"])
            if kind=="appearance":
                result["actualCoverListBrowse"]=actual_cover_browse(d)
                result["actualAppearanceCatalogueSearches"]=actual_appearance_query(d)
                result["actualSecondLoadedCoverPreview"]=actual_loaded_cover_preview(d)
            cases[name]=dict(passed=True,guest=g,native=native,result=result)
        except Exception as e:cases[name]=dict(passed=False,error=str(e));errors.append(name+": "+str(e))
    boots=[c["guest"]["bootId"] for c in cases.values() if c["passed"]]
    boots.extend(c["guest"]["externalLauncherRetry"]["firstBootId"] for c in cases.values() if c["passed"] and "externalLauncherRetry" in c["guest"])
    if len(boots)!=len(set(boots)):errors.append("Actual unique fresh guest boot identity reused")
    hashes={}
    for p in sorted(root.rglob("*")):
        if p.is_symlink():errors.append("Unsafe actual evidence symlink "+str(p.relative_to(root)))
        elif p.is_file() and p.name!="receipt.json":
            with p.open("rb") as stream:
                h=hashlib.sha256()
                for block in iter(lambda:stream.read(1024*1024),b""):h.update(block)
            hashes[str(p.relative_to(root))]=h.hexdigest()
    report=dict(format=1,revision=revision,gatePassed=not errors,noncanonical=True,canonicalCredit=0,physicalDevice=False,build=build,cases=cases,errors=errors,rawFileSHA256=hashes)
    if appearance_only:report.update(scope="appearance-only",fullArtworkGate=False)
    return report

def main():
    p=argparse.ArgumentParser();p.add_argument("--evidence",type=Path,required=True);p.add_argument("--revision",required=True);p.add_argument("--appearance-only",action="store_true")
    a=p.parse_args();report=seal(a.evidence,a.revision,a.appearance_only)
    (a.evidence/"receipt.json").write_text(json.dumps(report,indent=2,sort_keys=True)+"\n")
    print(json.dumps({"gatePassed":report["gatePassed"],"errors":report["errors"]}))
    raise SystemExit(0 if report["gatePassed"] else 1)
if __name__=="__main__":main()
