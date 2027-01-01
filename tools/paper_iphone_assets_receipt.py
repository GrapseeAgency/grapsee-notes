#!/usr/bin/env python3
"""Strict actual iPhone native authentic-artwork receipt. No canonical credit.
Each UI case requires original XCTest captures and independently observed
private synthetic notebook bytes. Selected-regular-file package proof is a
separate actual XCTest, never described as a successful Files selection."""
from __future__ import annotations
import argparse,base64,hashlib,io,json,math,re,subprocess,sys,tempfile
from pathlib import Path
from PIL import Image
from paper_draft_desk_receipt import (component,require,raw,fields,UUID,HEX,digest,bytes_file,obj,same_id,
    actual_notes,verify_iphone_build,attachment)
from paper_d_offline_smoke_receipt import strict_json,png_pixels
from paper_iphone_native_status import native_iphone_pass

TOOL=Path(__file__).parent
NOTE="00000000-0000-4000-8000-000000000002"
OWNER="PaperBatchCJourneyUITests"
METHODS={"sticker":"testActualPaperOrdinaryStickerRoundtripAndExport","cover-folder":"testActualPaperFolderArtworkIconAndNoteCover"}
PACK_OWNER="PaperActualSelectedPackTests"
PACK_METHOD="testActualAuthorizedSelectedRegularFileInstallRemovePortableArtwork"
WINTER=("sheet:a2a698409759f5014234ed2f2cb39a2193c9f8c300b8f02f735e7265c6f51f12:r01c01","0809f7927318c12c1357b2d8224291ef38ed5e5eb3bbbbdab3a19fd541b51355",(220,216),"Snowboarding kitten")
MARINE=("sheet:4f46ffd77aff7d6e7139d3e991f4f76bdd6748b721e190a1fad425663b60527b:r01c01","6bb4d50b54dbb0543d0900aea55b86b82ac741009d4e1070fa52f6b9d6d43172",(227,208),"Clownfish and anemone")
FOLDER=("sheet:903aec28b86ec79efd0be145578dad8611fe5f23582605ca964817aaf67148f1:r01c01","6aa78202b11482b3a0e729df253382d95c6b8b52b628c0c9ed7ea5b1c5719b54",(267,248),"Paraglider over hills")
COVER=("covers:cv-0168","86cbb6a24969fe3ef80c88427f714d5b2fc2119bd279ffef10f670b27cc49e85",(691,768),"Winter fir tree with snow · Washi book")
STAR=("sheet:44a2217105031f06680fe9cccf60995621ebcf43d7c4fc31c19bb769dde97835:r01c01","3cb35766076d41aed378f93499eab6f183a4d190db65821d4b8febb9b844ea4e",(119,121),"Starfish tide pool")
CRAB=("sheet:44a2217105031f06680fe9cccf60995621ebcf43d7c4fc31c19bb769dde97835:r01c02","181d65d5ec80d6332a5dc4d23c95db6611202e5439aaabfc19cbeb0fe7d6002a",(116,120),"Crab tide pool")
PACK_SHA="ad27408070a03ebfe754109f64200c3236896c0d7d3339fee58d9ce6d86b3e90"
PACK_MANIFEST_SHA="9601cfdd8127cfd30272c3bf434e819d2da34504f832b123ec1464e71301cb33"
EXPORT_NAMES={f"Product Roadmap.{x}":f"actual-sticker-export.{x}" for x in ("pdf","png","txt","md")}
STICKER_STAGES=("pack-files-picker","pack-files-canceled","sticker-cancel-selected","sticker-canceled","winter-selected","marine-selected",
 "stickers-inserted","sticker-move","sticker-resize","sticker-rotate","stickers-final-editor","stickers-reopened-reader",
 "sticker-export-txt-disclosure","sticker-export-md-disclosure")
COVER_STAGES=("folder-catalogue-cancel-selected","folder-catalogue-selected-before-outer-cancel","folder-catalogue-selected",
 "folder-artwork-reopened-preview","folder-artwork-reopened","folder-icon-reopened-preview","folder-icon-reopened","note-cover-catalogue-cancel-selected","note-cover-selected-before-outer-cancel",
 "note-cover-catalogue-selected","note-cover-pending","note-cover-reopened-reader","note-cover-removed-reopened")

def exact_png(encoded,expected):
    identifier,sha,dims,title=expected
    require(isinstance(encoded,str),"Actual portable artwork data is not base64 text")
    data=base64.b64decode(encoded,validate=True)
    require(base64.b64encode(data).decode()==encoded and digest(data)==sha,"Actual portable original artwork bytes differ")
    with Image.open(io.BytesIO(data)) as image:
        image.load();require(image.format=="PNG" and image.mode=="RGBA" and image.size==dims and image.getchannel("A").getextrema()[1]>0,
                             "Actual portable PNG dimensions/alpha differ")
    return data

def committed_art(data,expected):
    path=TOOL.parent/"ios/App/PaperAssets/starter/art"/(expected[1]+".png")
    require(bytes_file(path)==data,"Actual portable artwork differs from original checked-in authorized starter art")

def keyed(rows,kind):
    require(isinstance(rows,list) and all(isinstance(x,dict) and isinstance(x.get("id"),str) for x in rows),"Actual malformed "+kind)
    result={x["id"]:x for x in rows};require(len(result)==len(rows),"Actual duplicate "+kind)
    return result

def materialized(book,note):
    table=book.get("stickerAssets",{})
    require(isinstance(table,dict) and (not table or book.get("version")==11),"Actual portable notebook schema invalid")
    allnotes=list(actual_notes(book).values())+[r["note"] for r in book.get("revisions",[])]+[r["note"] for r in book.get("deletedNotes",[])]
    used=set()
    for n in allnotes:
        items=n.get("stickerPlacements",[])
        require(isinstance(items,list) and ("stickerPlacements" not in n or 1<=len(items)<=64),"Actual sparse placements malformed")
        require(len(keyed(items,"placement IDs"))==len(items),"Duplicate actual placement IDs")
        for item in items:
            require(set(item)=={"id","art","centerX","centerY","width","rotationDegrees"} and UUID.fullmatch(item["id"].lower()),"Actual placement schema invalid")
            a=item["art"];require(set(a)=={"catalogId","title","sha256","pixelWidth","pixelHeight"} and a["sha256"] in table,"Actual inline or unresolved portable artwork")
            payload=table[a["sha256"]]
            require(set(payload)=={"data","pixelWidth","pixelHeight"} and (a["pixelWidth"],a["pixelHeight"])==(payload["pixelWidth"],payload["pixelHeight"]),"Actual table dimensions differ")
            data=base64.b64decode(payload["data"],validate=True)
            require(base64.b64encode(data).decode()==payload["data"] and digest(data)==a["sha256"],"Actual table digest differs")
            used.add(a["sha256"])
    require(used==set(table),"Actual orphan/referenced sticker table mismatch")
    return [dict(p,art=dict(p["art"],data=table[p["art"]["sha256"]]["data"])) for p in note.get("stickerPlacements",[])]

def original_note_unchanged(a,b,allowed=()):
    ignore=set(allowed)|{"updatedAt","viewedAt"}
    require(all(a.get(k)==b.get(k) for k in set(a)|set(b) if k not in ignore),"Actual unexpected note data change")

def fixture_book(data):
    x=strict_json(data);require(isinstance(x,dict) and x.get("version") in (6,7,8,9,10,11),"Wrong actual iPhone notebook schema")
    notes=actual_notes(x);folders=keyed(x["folders"],"folders")
    require(len(notes)==17 and NOTE in notes and set(folders)=={"work","personal","journal","ideas","study","travel"},"Actual C fixture identity mismatch")
    target=notes[NOTE]
    require(target["title"]=="Product Roadmap" and "January release" in target["body"] and "Before we ship" in target["body"],
            "Actual original rich note missing")
    attachments=target.get("attachments",[])
    require(len(attachments)==1 and attachments[0]["name"]=="Launch brief.pdf","Actual original note attachment missing")
    return dict(document=x,notes=notes,folders=folders,target=target)

def originals_unchanged(a,b,folder=False,allowed=()):
    require(set(a["notes"])==set(b["notes"]),"Unexpected actual note creation/deletion")
    for k,n in a["notes"].items():
        if k==NOTE:original_note_unchanged(n,b["notes"][k],allowed)
        else:require(n==b["notes"][k],"Actual unrelated note mutation")
    for k,f in a["folders"].items():
        if k!="work" or not folder:require(f==b["folders"][k],"Actual unrelated folder mutation")
    for k in ("tags","collections","recentSearches","deletedNotes"):
        require(a["document"].get(k,[])==b["document"].get(k,[]),"Actual unrelated notebook metadata changed")

def cover_bytes(value,expected):
    require(isinstance(value,dict) and value.get("width")==expected[2][0] and value.get("height")==expected[2][1] and value.get("mimeType")=="image/png","Actual custom cover metadata differs")
    return exact_png(value.get("data"),expected)

def round_swift(v):
    require(type(v) in (int,float) and math.isfinite(v),"Actual nonfinite placement")
    return math.floor(v+.5) if v>=0 else math.ceil(v-.5)

def geometry_label(p):
    return "X %d%%, Y %d%%, width %d%%, rotation %d°"%(round_swift(p["centerX"]*100),round_swift(p["centerY"]*100),round_swift(p["width"]*100),round_swift(p["rotationDegrees"]))

def geom_parts(s):
    match=re.fullmatch(r"X (-?\d+)%, Y (-?\d+)%, width (\d+)%, rotation (-?\d+)°",s)
    require(match is not None,"Actual native geometry readout malformed")
    return tuple(map(int,match.groups()))

def parse_facts(text):
    return dict(re.findall(r"(?m)^([A-Za-z]+)=([^\n]+)$",text))

def verify_source(root,revision):
    before=obj(root/"source-manifest-before.json");after=obj(root/"source-manifest-after.json")
    require(before==after and before.get("revision")==revision and before.get("platform")=="iphone-assets","Actual tracked source before/after mismatch")
    files=before["files"];require(isinstance(files,dict) and len(files)>100,"Actual whole source inventory missing")
    required={".github/workflows/paper-iphone-assets-evidence.yml","ios/UITests/PaperBatchCJourneyUITests.swift","ios/Package.swift",
     "ios/Tests/NotesCoreTests/PaperActualSelectedPackTests.swift","tools/paper_iphone_assets_observer.py","tools/paper_iphone_assets_receipt.py",
     "tools/verify-iphone-native-sticker-export-pixels.py","tools/verify-native-sticker-export-pixels.py","tools/paper-batch-c-fixture-manifest.json","tools/paper_iphone_assets_bundle.py"}
    fixture=obj(TOOL/"paper-batch-c-fixture-manifest.json")["files"]
    required.update(row["path"] for row in fixture)
    require(required.issubset(files),"Actual exact scoped source/fixture inventory missing")
    for path,row in files.items():
        require(not Path(path).is_absolute() and ".." not in Path(path).parts and
           (path.startswith(("ios/","tools/")) or path in {".github/workflows/paper-iphone-assets-evidence.yml",*(row["path"] for row in fixture)}) and
           set(row)=={"blob","sha256","bytes","mode"} and re.fullmatch(r"[0-9a-f]{40}",row["blob"]) and HEX.fullmatch(row["sha256"])
           and type(row["bytes"]) is int and row["bytes"]>=0 and row["mode"] in ("100644","100755"),"Invalid actual tracked source entry")
    for f in fixture:
        require(files[f["path"]]["sha256"]==f["sha256"] and files[f["path"]]["bytes"]==f["bytes"],"Actual authorized C media source mismatch")
    return files

def verify_result(d,owner,method,guest,summary_name="actual-xcresult-summary.json",tests_name="actual-xcresult-tests.json"):
    require(native_iphone_pass(d),"Actual native XCTest pipeline/runner did not pass")
    require(re.search(r"(?m)^\s*Test Case '-\[(?:[^ ]+[.])?"+re.escape(owner)+r" "+method+r"\]' passed ",raw(d/"test.log")),
            "Actual requested exact XCTest log missing")
    summary=obj(d/summary_name)
    for k,v in (("totalTestCount",1),("passedTests",1),("failedTests",0),("skippedTests",0)):
        require(type(summary.get(k)) is int and summary[k]==v,"Wrong actual XCTest count")
    require(summary.get("result")=="Passed" and not summary.get("testFailures") and summary.get("expectedFailures",0)==0,"Actual XCTest summary failed")
    configs=summary.get("devicesAndConfigurations")
    require(isinstance(configs,list) and len(configs)==1 and configs[0].get("device",{}).get("deviceId")==guest and
            configs[0]["device"].get("modelName")=="iPhone 16" and configs[0]["device"].get("platform")=="iOS Simulator","Wrong actual native result device")
    cases=list(component("paper-storage-iphone-receipt").case_nodes(obj(d/tests_name)))
    require(len(cases)==1 and cases[0][0].get("result")=="Passed" and any(owner in p for p in cases[0][1]) and
            any(str(cases[0][0].get(k,"")).removesuffix("()").split("/")[-1].split(".")[-1]==method for k in ("name","nodeIdentifier")),
            "Actual exact native result method missing")

def guest_pass(d,label,build):
    theme,case=label.split("-",1);g=fields(d/"guest.txt")
    require(set(g)=={"udid","device","runtime","theme"} and g["theme"]==theme and g["device"].endswith(".iPhone-16") and g["runtime"].startswith("com.apple.CoreSimulator.SimRuntime.iOS-"),"Wrong fresh actual device/theme")
    same_id(g["udid"]);require(g["udid"]!=build["buildDevice"],"Actual build device reused")
    before=strict_json(bytes_file(d/"guest-before.json"))
    require(isinstance(before,list) and len(before)==1 and before[0].get("udid")==g["udid"] and before[0].get("state")=="Booted" and before[0].get("isAvailable") is True,"Actual fresh guest missing")
    require(strict_json(bytes_file(d/"guest-after.json"))==[],"Actual disposable guest deletion missing")
    require(raw(d/"preinstall-status.txt").strip().isdigit() and int(raw(d/"preinstall-status.txt").strip())!=0 and raw(d/"preinstall.log").strip(),"Actual app absence before installation missing")
    for n in ("appearance-before.txt","appearance-after.txt"):require(raw(d/n).strip().lower()==theme.lower(),"Actual native appearance differs")
    require(raw(d/"content-size.txt").strip(),"Actual native content size missing")
    require(fields(d/"instrument-request.txt")=={"method":METHODS[case],"theme":theme,"case":case},"Wrong actual exact invocation")
    verify_result(d,OWNER,METHODS[case],g["udid"])
    require(obj(d/"code-before.json")==obj(d/"code-after.json")==build["code"],"Actual code changed during native journey")
    require(obj(d/"artwork-before.json")==obj(d/"artwork-after.json")==build["artwork"],"Actual artwork resources changed during native journey")
    return g

def capture(d,key):
    stem="diagnostic-paper-authentic-"+key
    pic=attachment(d,stem,".png");hier=attachment(d,stem+"-hierarchy",".txt")
    h=raw(hier);require(h.startswith("NONCANONICAL actual native "+key+"\n"),"Wrong genuine stage label")
    pids=re.findall(r"(?m)^(?:Optional\()?Attributes: Application, [^\n]*?pid: (\d+), label: 'Grapsee Notes'\s*$",h)
    require(len(pids)==1 and int(pids[0])>0,"Actual foreground app PID missing")
    windows=re.findall(r"(?m)^\s*Window \(Main\),[^\n]*?\{\{([-0-9.]+),\s*([-0-9.]+)\},\s*\{([0-9.]+),\s*([0-9.]+)\}\}\s*$",h)
    require(len(windows)==1,"Actual Main portrait window missing")
    x,y,w,hp=map(float,windows[0]);require(abs(x)<=1 and abs(y)<=1 and (w,hp)==(393,852),"Actual portrait viewport differs")
    encoded,exif,display=component("paper_iphone_capture_orientation").inspect_png(pic)
    require(exif in (None,1) and encoded==display and abs(display[0]-3*w)<=2 and abs(display[1]-3*hp)<=2,"Actual native raw PNG scale differs")
    return dict(pid=int(pids[0]),pngSHA256=digest(bytes_file(pic)),hierarchySHA256=digest(bytes_file(hier)),
                pixels=png_pixels(bytes_file(pic),*display,True),facts=parse_facts(h),hierarchy=h)

def observations(d,guest):
    m=obj(d/"host-observation-manifest.json")
    require(m.get("guest")==guest and isinstance(m.get("entries"),dict) and 1<=len(m["entries"])<=24,"Actual host snapshots missing")
    docs={}
    for sha,size in m["entries"].items():
        require(HEX.fullmatch(sha) and type(size) is int and 0<size<=16*1024*1024,"Actual private snapshot metadata invalid")
        data=bytes_file(d/f"host-notebook-{sha}.json")
        require(len(data)==size and digest(data)==sha,"Actual host private snapshot bytes changed")
        docs[sha]=fixture_book(data)
    require(sum(m["entries"].values())<=128*1024*1024 and m["finalSHA256"] in docs,"Actual snapshot budget/final identity invalid")
    rows=[strict_json(line.encode()) for line in raw(d/"host-observations.jsonl").splitlines()]
    require(len(rows)>=3 and all(r.get("guest")==guest and type(r.get("monotonicNs")) is int and
       all(r.get(k) is True for k in ("explicitDraftAbsent","mediaAbsent","packStoreAbsent")) for r in rows),"Actual same guest scoped observer proof missing")
    require(all(a["monotonicNs"]<b["monotonicNs"] for a,b in zip(rows,rows[1:])),"Actual observer time order invalid")
    ordered=[]
    for r in rows:
        pid=r.get("pid");pr=r.get("processRows");sha=r.get("notebookSHA256")
        require(isinstance(pr,list) and all(isinstance(x,str) and re.fullmatch(r"(?:-|[0-9]+)\s+-?[0-9]+\s+(?:UIKitApplication:com[.]grapsee[.]notes\[[^\]]+\](?:\[[^\]]+\])*|application[.]com[.]grapsee[.]notes(?:[.][0-9]+)*)",x) for x in pr),"Actual launchctl scope invalid")
        if pid is not None:require(type(pid) is int and pid>0 and any(re.match(r"^"+str(pid)+r"\s",x) for x in pr),"Actual observer PID not linked")
        else:require(not any(re.match(r"^[0-9]+\s",x) for x in pr),"Actual observed absent process conflicts with live row")
        if sha is not None:
            require(sha in docs,"Actual observation file not retained")
            if sha not in ordered:ordered.append(sha)
    require(set(ordered)==set(docs) and rows[-1]["notebookSHA256"]==m["finalSHA256"],"Actual host snapshots/observations differ")
    return m,rows,docs,ordered

def prove_process(rows,pids):
    require(len(pids)==len(set(pids)),"Actual distinct process stages reused")
    cursor=-1
    for i,pid in enumerate(pids):
        if i:
            absent=next((j for j in range(cursor+1,len(rows)) if rows[j]["pid"] is None),None)
            require(absent is not None,"Actual app termination not observed");cursor=absent
        actual=next((j for j in range(cursor+1,len(rows)) if rows[j]["pid"]==pid),None)
        require(actual is not None,"Actual reopened native PID not independently observed");cursor=actual
    return pids

def has(c,key,*tokens):
    require(all(t in c[key]["hierarchy"] for t in tokens),"Actual native stage missing exact token "+key)

def sticker_case(d,g,c,m,rows,docs,ordered):
    require(len(ordered)>=2,"No actual durable selected sticker save observed")
    initial=docs[ordered[0]];final=docs[m["finalSHA256"]]
    require(not initial["target"].get("stickerPlacements") and not initial["document"].get("stickerAssets"),"Fresh original note not sticker-free")
    originals_unchanged(initial,final,allowed=("stickerPlacements",))
    items=materialized(final["document"],final["target"])
    require(len(items)==2 and set(final["document"]["stickerAssets"])=={WINTER[1],MARINE[1]},"Actual two original embedded artwork references missing")
    by={p["art"]["catalogId"]:p for p in items}
    require(set(by)=={WINTER[0],MARINE[0]},"Wrong actual selected artwork IDs")
    sources={}
    for expected,file in ((WINTER,"diagnostic-sticker-winter-source.png"),(MARINE,"diagnostic-sticker-marine-source.png")):
        p=by[expected[0]];a=p["art"]
        require(a["title"]==expected[3] and a["sha256"]==expected[1] and (a["pixelWidth"],a["pixelHeight"])==expected[2],"Actual selected art metadata differs")
        data=exact_png(a["data"],expected);committed_art(data,expected);sources[file]=data
    facts=c["stickers-final-editor"]["facts"];initialfacts=c["stickers-inserted"]["facts"]
    require(set(facts)=={"winter","marine","winterGeometry","marineGeometry"} and set(initialfacts)==set(facts),"Actual native placement readouts missing")
    for key,expected in (("winter",WINTER),("marine",MARINE)):
        p=by[expected[0]];require(same_id(facts[key],p["id"])==same_id(initialfacts[key],p["id"]),"Actual persisted placement ID changed")
        require(facts[key+"Geometry"]==geometry_label(p),"Actual saved geometry differs from native readout")
    require(facts["marineGeometry"]==initialfacts["marineGeometry"],"Actual unrelated marine sticker moved")
    prev=initialfacts["winterGeometry"]
    for key in ("move","resize","rotate"):
        move=c["sticker-"+key]["facts"];require(set(move)=={"placement","before","after"} and same_id(move["placement"],facts["winter"])==facts["winter"].lower() and move["before"]==prev,"Actual consecutive native gesture ownership/geometry changed")
        a=geom_parts(prev);b=geom_parts(move["after"])
        if key=="move":require(abs(a[0]-b[0])>=2,"Actual native movement not meaningful")
        elif key=="resize":require(b[2]-a[2]>=3,"Actual native resize not meaningful")
        else:require(min(abs(b[3]-a[3]),360-abs(b[3]-a[3]))>=10,"Actual native rotation not meaningful")
        prev=move["after"]
    a=geom_parts(prev);b=geom_parts(facts["winterGeometry"])
    require(b[3]==((a[3]+15+180)%360)-180,"Actual accessible rotation not exact 15 degrees")
    has(c,"pack-files-picker","Cancel")
    has(c,"pack-files-canceled","paper-asset-pack-manager","paper-packs-import")
    has(c,"sticker-cancel-selected","paper-sticker-art-"+WINTER[0],WINTER[3],"paper-sticker-picker-insert")
    has(c,"sticker-canceled","note-title","Product Roadmap");require("editor-sticker-region" not in c["sticker-canceled"]["hierarchy"],"Canceled native selection produced a sticker region")
    has(c,"winter-selected","paper-sticker-art-"+WINTER[0],WINTER[3])
    has(c,"marine-selected","paper-sticker-art-"+MARINE[0],MARINE[3])
    has(c,"stickers-reopened-reader","detail-sticker-board","detail-sticker-"+facts["winter"],"detail-sticker-"+facts["marine"],WINTER[3],MARINE[3])
    require(any(r["note"].get("id","").lower()==NOTE and not r["note"].get("stickerPlacements") for r in final["document"].get("revisions",[])),"Actual preceding note version absent")
    p1=c["pack-files-picker"]["pid"];p2=c["stickers-reopened-reader"]["pid"]
    require(all(c[k]["pid"]==p1 for k in STICKER_STAGES[:11]) and all(c[k]["pid"]==p2 for k in STICKER_STAGES[11:]),"Actual native stage process changed unexpectedly")
    prove_process(rows,[p1,p2])
    require(set(m["exports"])==set(EXPORT_NAMES),"Actual four native export outputs absent")
    for name,out in EXPORT_NAMES.items():
        row=m["exports"][name];data=bytes_file(d/out)
        require(row=={"name":out,"sha256":digest(data),"bytes":len(data)},"Actual export byte receipt differs")
    txt=raw(d/EXPORT_NAMES["Product Roadmap.txt"]);md=raw(d/EXPORT_NAMES["Product Roadmap.md"])
    for t in (txt,md):require("Product Roadmap" in t and "January release" in t and WINTER[3] in t and MARINE[3] in t,"Actual text export content/source names missing")
    require("artwork not embedded in text; choose PDF or PNG for images" in txt and "Artwork is not embedded in Markdown. Choose PDF or PNG for images." in md,"Actual export omission disclosures differ")
    for fmt in ("txt","md"):has(c,"sticker-export-"+fmt+"-disclosure","paper-share-sticker-format-notice","omits sticker artwork","PDF or PNG")
    share={}
    for fmt in ("pdf","png","txt","md"):
        pic=attachment(d,"diagnostic-paper-export-authentic-sticker-"+fmt+"-system-share",".png")
        enc,exif,display=component("paper_iphone_capture_orientation").inspect_png(pic)
        require(exif in (None,1) and enc==display and abs(display[0]-1179)<=2 and abs(display[1]-2556)<=2,"Actual native system share screenshot scale missing")
        share[fmt]=dict(sha256=digest(bytes_file(pic)),pixels=png_pixels(bytes_file(pic),*display,True))
    # Derived proof is explicitly materialized from independently observed
    # native saved raw notebook, not a generated expected render.
    with tempfile.TemporaryDirectory() as x:
        tmp=Path(x);(tmp/"diagnostic-sticker-placement-final.json").write_text(json.dumps(items))
        for name,data in sources.items():(tmp/name).write_bytes(data)
        export=tmp/"pixel-proof.json"
        subprocess.run([sys.executable,str(TOOL/"verify-iphone-native-sticker-export-pixels.py"),"--evidence-dir",str(tmp),
           "--png",str(d/EXPORT_NAMES["Product Roadmap.png"]),"--pdf",str(d/EXPORT_NAMES["Product Roadmap.pdf"]),"--output",str(export)],check=True)
        pixels=obj(export)
    return dict(placements=[dict(id=p["id"],source=p["art"]["sha256"],geometry=geometry_label(p)) for p in items],
                initialSHA256=ordered[0],finalSHA256=m["finalSHA256"],actualProcess=[p1,p2],actualShare=share,exportPixels=pixels,filesPickerSelection=False)

def cover_case(d,g,c,m,rows,docs,ordered):
    initial=docs[ordered[0]];final=docs[m["finalSHA256"]];before=initial["target"];oldfolder=initial["folders"]["work"]
    require(before.get("paperCoverIndex")==5 and before.get("customCover") is None and not before.get("hideCover") and oldfolder.get("catalogArtworkID") is None,"Actual original source cover/folder baseline differs")
    originals_unchanged(initial,final,folder=True,allowed=("customCover","paperCoverIndex","artworkIndex","hideCover"))
    folder_idx=next((i for i,k in enumerate(ordered) if docs[k]["folders"]["work"].get("catalogArtworkID")==FOLDER[0]),None)
    require(folder_idx is not None,"No actual persisted typed folder artwork observed")
    folder=docs[ordered[folder_idx]]["folders"]["work"]
    require(folder.get("catalogArtworkSHA256")==FOLDER[1] and folder.get("icon")==13 and folder.get("color")==oldfolder.get("color"),"Actual typed folder metadata/icon or unchanged color differs")
    data=cover_bytes(folder.get("customCover"),FOLDER);committed_art(data,FOLDER)
    for k in set(oldfolder)|set(folder):
        if k not in ("catalogArtworkID","catalogArtworkSHA256","customCover","icon","paperIllustration","cover"):
            require(oldfolder.get(k)==folder.get(k),"Actual unrelated Work folder metadata changed")
    removed_idx=next((i for i,k in enumerate(ordered) if i>folder_idx and docs[k]["folders"]["work"].get("paperIllustration")==-1 and docs[k]["folders"]["work"].get("icon")==13 and docs[k]["folders"]["work"].get("customCover") is None),None)
    require(removed_idx is not None,"Actual explicit folder artwork removal with same icon missing")
    finalfolder=final["folders"]["work"]
    require(finalfolder==docs[ordered[removed_idx]]["folders"]["work"] and finalfolder.get("catalogArtworkID") is None and finalfolder.get("catalogArtworkSHA256") is None and finalfolder.get("color")==oldfolder.get("color"),"Actual final plain folder persistence differs")
    for k in set(oldfolder)|set(finalfolder):
        if k not in ("catalogArtworkID","catalogArtworkSHA256","customCover","icon","paperIllustration","cover"):
            require(oldfolder.get(k)==finalfolder.get(k),"Actual unrelated final Work folder metadata changed")
    cover_idx=next((i for i,k in enumerate(ordered) if i>removed_idx and docs[k]["target"].get("customCover") is not None),None)
    require(cover_idx is not None,"No actual durable custom note cover observed")
    note=docs[ordered[cover_idx]]["target"]
    require(not note.get("hideCover") and note.get("paperCoverIndex") is None,"Actual custom cover still has incompatible selection")
    data=cover_bytes(note["customCover"],COVER);committed_art(data,COVER)
    require(final["target"].get("hideCover") is True and final["target"].get("customCover") is None and final["target"].get("paperCoverIndex") is None and not final["target"].get("stickerPlacements"),"Actual note cover Remove not durable")
    require(any(r["note"].get("id","").lower()==NOTE and r["note"].get("paperCoverIndex")==5 for r in final["document"].get("revisions",[])),"Actual previous original cover version missing")
    require(any(r["note"].get("id","").lower()==NOTE and r["note"].get("customCover") == note["customCover"] for r in final["document"].get("revisions",[])),"Actual previous custom cover history missing")
    for k in ("folder-catalogue-cancel-selected","folder-catalogue-selected-before-outer-cancel","folder-catalogue-selected"):
        has(c,k,"paper-catalogue-cover-"+FOLDER[0],FOLDER[3],"paper-catalogue-cover-apply")
    has(c,"folder-artwork-reopened-preview","paper-folder-appearance-preview","paper-folder-appearance-status","Catalogue folder artwork")
    has(c,"folder-artwork-reopened","paper-folder-appearance-icon-13")
    has(c,"folder-icon-reopened-preview","paper-folder-appearance-preview","paper-folder-appearance-status","No artwork")
    has(c,"folder-icon-reopened","paper-folder-appearance-icon-13")
    for k in ("note-cover-catalogue-cancel-selected","note-cover-selected-before-outer-cancel","note-cover-catalogue-selected"):
        has(c,k,"paper-catalogue-cover-"+COVER[0],COVER[3],"paper-catalogue-cover-apply")
    has(c,"note-cover-pending","editor-custom-cover-preview",COVER[3])
    has(c,"note-cover-reopened-reader","detail-note-cover")
    has(c,"note-cover-removed-reopened","editor-preset-cover-preview","No cover","paper-cover-remove")
    pids=[c[k]["pid"] for k in ("folder-catalogue-selected","folder-artwork-reopened","folder-icon-reopened","note-cover-reopened-reader","note-cover-removed-reopened")]
    require(all(c[k]["pid"]==pids[0] for k in COVER_STAGES[:3]) and
            c["folder-artwork-reopened-preview"]["pid"]==pids[1] and c["folder-icon-reopened-preview"]["pid"]==pids[2] and
            all(c[k]["pid"]==pids[2] for k in COVER_STAGES[7:11]),"Actual asset native stage process mismatch")
    prove_process(rows,pids)
    require(not m["exports"],"Unexpected actual cover/folder export")
    return dict(initialSHA256=ordered[0],folderArtworkSHA256=ordered[folder_idx],folderRemovedSHA256=ordered[removed_idx],
                coverSHA256=ordered[cover_idx],finalSHA256=m["finalSHA256"],actualProcess=pids,
                folderOriginalDigest=FOLDER[1],coverOriginalDigest=COVER[1],retainedIcon=13)

def verify_ui_case(d,label,build):
    g=guest_pass(d,label,build);kind=label.split("-",1)[1]
    m,rows,docs,ordered=observations(d,g["udid"])
    captures={key:capture(d,key) for key in STICKER_STAGES if kind=="sticker"} if kind=="sticker" else {key:capture(d,key) for key in COVER_STAGES}
    details=sticker_case(d,g,captures,m,rows,docs,ordered) if kind=="sticker" else cover_case(d,g,captures,m,rows,docs,ordered)
    proof=attachment(d,"diagnostic-paper-authentic-"+("sticker-functional" if kind=="sticker" else "cover-folder-functional")+"-proof",".txt")
    require(raw(proof).startswith("NONCANONICAL native functional evidence\n"),"Actual final native functional proof missing")
    for v in captures.values():v.pop("hierarchy");v.pop("facts")
    return dict(passed=True,guest=g,captures=captures,proofSHA256=digest(bytes_file(proof)),**details)

def package_attachment(d,stem,ext=None):
    # Generic actual public.data attachments may have a native-generated
    # extension. Identity is strictly anchored and exact bytes/magic are
    # checked independently below, not inferred from filename.
    groups=strict_json(bytes_file(d/"manifest.json"));require(isinstance(groups,list),"Actual package attachments missing")
    pattern=re.compile(re.escape(stem)+r"_(?:0|[1-9][0-9]*)_[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}(?:\.[A-Za-z0-9]+)?")
    hits=[]
    for group in groups:
        require(isinstance(group,dict) and isinstance(group.get("attachments",[]),list),"Actual attachment group malformed")
        for row in group.get("attachments",[]):
            name=row.get("suggestedHumanReadableName");file=row.get("exportedFileName")
            if isinstance(name,str) and (name==stem or pattern.fullmatch(name)):
                require(isinstance(file,str) and Path(file).name==file and (ext is None or file.endswith(ext)),"Actual package attachment path/type mismatch")
                hits.append(d/file)
    require(len(hits)==1,"Actual unique package original attachment absent: "+stem)
    return bytes_file(hits[0])

def pack_version(value):
    require(isinstance(value,str) and re.fullmatch(r"\d+\.\d+(?:\.\d+)?",value.strip()),"Actual native iOS SDK/runtime version invalid")
    return tuple(int(x) for x in value.strip().split("."))

def supported_pack_device(sdk,devices,runtimes):
    sdk_version=pack_version(sdk)
    device_id="com.apple.CoreSimulator.SimDeviceType.iPhone-16"
    require(isinstance(devices,dict) and isinstance(devices.get("devicetypes"),list) and
        len([x for x in devices["devicetypes"] if isinstance(x,dict) and x.get("name")=="iPhone 16" and x.get("identifier")==device_id])==1,
        "Actual exact iPhone 16 device type unavailable")
    require(isinstance(runtimes,dict) and isinstance(runtimes.get("runtimes"),list),"Actual simulator runtime inventory absent")
    matching=[]
    for row in runtimes["runtimes"]:
        if not isinstance(row,dict) or row.get("isAvailable") is not True:continue
        ident=row.get("identifier")
        if not isinstance(ident,str) or not ident.startswith("com.apple.CoreSimulator.SimRuntime.iOS-"):continue
        version=pack_version(row.get("version"))
        require(ident=="com.apple.CoreSimulator.SimRuntime.iOS-"+"-".join(map(str,version)),
            "Actual iOS runtime identifier/version mismatch")
        if version[:2]==sdk_version[:2]:matching.append((version,ident))
    require(matching and len({y for _,y in matching})==len(matching),"No unique actual available native iOS runtime matching selected Xcode SDK")
    return device_id,max(matching)[1]

def actual_pack_destination(text,udid,sdk):
    same_id(udid);expected=pack_version(sdk)[:2]
    active=False;found=[]
    for line in text.splitlines():
        if re.match(r"^\s*Available destinations for ",line):active=True;continue
        if re.match(r"^\s*Ineligible destinations for ",line):active=False;continue
        if not active:continue
        if not re.match(r"^\s*\{",line):continue
        tokens=dict((k.strip(),v.strip()) for k,v in re.findall(r"(?:\{|,)\s*([^,:{}]+):([^,{}]+)",line))
        if tokens.get("id","").lower()==udid.lower():
            require(tokens.get("platform")=="iOS Simulator" and tokens.get("name")=="iPhone 16" and
                pack_version(tokens.get("OS"))[:2]==expected,"Actual exact package destination is not the expected supported iPhone 16")
            found.append(tokens)
    require(len(found)==1,"Actual unique eligible selected package destination missing")
    return found[0]

def verify_pack(root,revision,source):
    copied=obj(root/"package-copy-before.json");after=obj(root/"package-copy-after.json")
    expected={k:{"bytes":v["bytes"],"sha256":v["sha256"]} for k,v in source.items() if k=="ios/Package.swift" or k.startswith(("ios/Sources/","ios/Tests/"))}
    require(copied==after==expected and len(expected)>100,"Actual isolated package source copy/after proof differs")
    source_starter="ios/App/PaperAssets/starter/manifest.json";test_starter="ios/Tests/NotesCoreTests/ArtworkFixture/starter/manifest.json"
    require(source[source_starter]["sha256"]==source[test_starter]["sha256"]=="09dc72b4759ecb35927261f0586a0df2b229152fc358b0161016e22308150c65","Actual fixture starter metadata differs from current authorized resource")
    g=fields(root/"simulator.txt");require(set(g)=={"device","runtime","udid","scheme"} and g["device"].endswith(".iPhone-16") and g["runtime"].startswith("com.apple.CoreSimulator.SimRuntime.iOS-"),"Wrong actual package native simulator")
    sdk=raw(root/"iphone-sdk-version.txt")
    device,runtime=supported_pack_device(sdk,obj(root/"device-types.json"),obj(root/"available-runtimes.json"))
    require((g["device"],g["runtime"])==(device,runtime),"Actual package selected device/runtime differs from exact supported SDK inventory")
    actual_pack_destination(raw(root/"xcode-destinations.txt"),g["udid"],sdk)
    require(raw(root/"cleanup-status.txt").strip()=="deleted="+g["udid"] and not any(row["udid"].lower()==g["udid"].lower() for rows in obj(root/"post-cleanup-devices.json")["devices"].values() for row in rows),"Actual selected-file Simulator cleanup missing")
    require(raw(root/"package-scheme.txt").strip()==g["scheme"] and g["scheme"] in (obj(root/"schemes.json").get("workspace") or obj(root/"schemes.json").get("project") or {}).get("schemes",[]),"Actual package scheme mismatch")
    require(raw(root/"xcode-version.txt").startswith("Xcode ") and raw(root/"iphone-sdk-version.txt").strip(),"Actual Apple SDK proof missing")
    verify_result(root,PACK_OWNER,PACK_METHOD,g["udid"],"result-summary.json","result-tests.json")
    results=root/"SelectedPackNative.xcresult";require(results.is_dir() and not results.is_symlink() and any(results.iterdir()),"Actual package result bundle absent")
    members=[p for p in results.rglob("*")];require(all(not p.is_symlink() and (p.is_file() or p.is_dir()) for p in members) and any(p.is_file() for p in members),"Unsafe/empty actual result bundle")
    a={k:package_attachment(root,"diagnostic-paper-selected-pack-"+k,ext) for k,ext in
       (("source",None),("corrupt-source",None),("notebook-before",".json"),("notebook-installed",".json"),("notebook-after-removal",".json"),
        ("portable",".json"),("explicit-draft",".json"),("actual-star",".png"),("actual-crab",".png"))}
    require(len(a["source"])==63463 and digest(a["source"])==PACK_SHA,"Wrong actual selected authorized source pack")
    fixture="ios/Tests/NotesCoreTests/ArtworkFixture/qa-coastal-two-001.gpaperpack"
    require(fixture in source and source[fixture]["sha256"]==PACK_SHA and bytes_file(TOOL.parent/fixture)==a["source"],"Actual selected source differs from exact tracked fixture")
    require(a["corrupt-source"]==a["source"][:-1]+bytes([a["source"][-1]^1]),"Actual corrupt negative fixture differs")
    require(a["source"].startswith(b"GRAPSEE-PAPER-PACK\n"),"Actual selected pack magic missing")
    loc=len(b"GRAPSEE-PAPER-PACK\n");length=int.from_bytes(a["source"][loc:loc+4],"big");start=loc+4
    manifest=a["source"][start:start+length];require(digest(manifest)==PACK_MANIFEST_SHA,"Actual selected pack manifest differs")
    payload=a["source"][start+length:]
    pack=strict_json(manifest);require(pack["packId"]=="qa-coastal-two-001" and len(pack["entries"])==2,"Actual selected pack ID/count differs")
    offset=0
    for e,expected,k in zip(pack["entries"],(STAR,CRAB),("actual-star","actual-crab")):
        count=e["byteCount"];data=payload[offset:offset+count];offset+=count
        require(e["id"]==expected[0] and e["sha256"]==expected[1] and e["title"]==expected[3] and (e["width"],e["height"])==expected[2]
                and set(e["roles"])=={"folder","sticker"} and data==a[k] and digest(data)==expected[1],"Actual selected genuine pack payload differs")
    require(offset==len(payload),"Actual pack payload length mismatch")
    require(a["notebook-installed"]==a["notebook-after-removal"]==a["portable"],"Actual portable notebook changed through pack removal")
    before=strict_json(a["notebook-before"]);book=strict_json(a["portable"]);old=actual_notes(before);new=actual_notes(book)
    require(len(old)==1 and len(new)==2 and all(new.get(k)==v for k,v in old.items()),"Actual original note not preserved")
    note=next(n for k,n in new.items() if k not in old);require(note["title"]=="Portable selected art" and note["body"]=="Only the selected artwork is embedded.","Wrong actual selected art note")
    items=materialized(book,note);require(len(items)==1 and items[0]["art"]["catalogId"]==STAR[0] and exact_png(items[0]["art"]["data"],STAR)==a["actual-star"],"Actual portable sticker missing")
    folders=keyed(book["folders"],"folders");oldfolders=keyed(before["folders"],"folders")
    folder=folders["personal"];require(folder.get("catalogArtworkID")==CRAB[0] and folder.get("catalogArtworkSHA256")==CRAB[1] and folder.get("icon")==13 and folder.get("color")==2 and cover_bytes(folder["customCover"],CRAB)==a["actual-crab"],"Actual portable typed folder missing")
    require(set(folders)==set(oldfolders) and all(folders[k]==v for k,v in oldfolders.items() if k!="personal"),"Actual unrelated folder changed")
    require(all(folder.get(k)==oldfolders["personal"].get(k) for k in set(folder)|set(oldfolders["personal"]) if k not in ("color","icon","cover","paperIllustration","customCover","catalogArtworkID","catalogArtworkSHA256")),"Actual unrelated personal folder metadata changed")
    require(all(book.get(k,[])==before.get(k,[]) for k in ("tags","collections","recentSearches","deletedNotes")),"Actual unrelated package notebook fields changed")
    draft=strict_json(a["explicit-draft"]);require(draft.get("version")==9 and same_id(draft["draft"]["id"],note["id"])==note["id"].lower(),"Actual portable draft identity differs")
    require(draft["draft"]["stickerPlacements"]==items,"Actual portable explicit draft art differs")
    marker=re.findall(r"(?m)^PAPER_ACTUAL_SELECTED_PACK platform=iPhoneSimulator source=([0-9a-f]{64}) manifest=([0-9a-f]{64}) installed=2 star=([0-9a-f]{64}) crab=([0-9a-f]{64}) notebook=([0-9a-f]{64}) portable=([0-9a-f]{64}) afterRemoval=([0-9a-f]{64}) exactCleanup=true filesPickerSelection=false\s*$",raw(root/"test.log"))
    h=digest(a["portable"]);require(marker==[(PACK_SHA,PACK_MANIFEST_SHA,STAR[1],CRAB[1],h,h,h)],"Actual native pack marker/bytes differ")
    return dict(passed=True,guest=g,packSHA256=PACK_SHA,notebookSHA256=h,actualSelectedLocalRegularFile=True,filesPickerSelection=False,
                actualArtSHA256=[STAR[1],CRAB[1]],attachments={k:digest(v) for k,v in a.items()})

def seal(root,revision,partition):
    errors=[];cases={};build=None;source=None
    try:source=verify_source(root,revision)
    except Exception as e:errors.append("source: "+str(e))
    if partition=="ui":
        try:
            build=verify_iphone_build(root,revision)
            artwork=obj(root/"build-artwork.json")
            expectedArtwork={k.removeprefix("ios/App/PaperAssets/"):{"bytes":v["bytes"],"sha256":v["sha256"]} for k,v in source.items() if k.startswith("ios/App/PaperAssets/")}
            require(len(artwork)==84 and artwork==expectedArtwork==obj(root/"artwork-after-fixture.json"),"Actual bundled original artwork/source bytes mismatch")
            build["artwork"]=artwork
            fixture=obj(root/"test-only-media-proof.json")
            expected=obj(TOOL/"paper-batch-c-fixture-manifest.json")["files"]
            require(fixture=={Path(row["path"]).name:{"bytes":row["bytes"],"sha256":row["sha256"]} for row in expected} and obj(root/"code-before-fixture.json")==obj(root/"code-after-fixture.json")==build["code"],"Actual test-only fixture/code identity differs")
        except Exception as e:errors.append("build: "+str(e));build=None
        for label in (f"{t}-{k}" for t in ("Light","Dark") for k in METHODS):
            try:
                require(source is not None and build is not None,"Actual complete source/build proof unavailable")
                cases[label]=verify_ui_case(root/"raw"/label,label,build)
            except Exception as e:cases[label]={"passed":False,"error":str(e)};errors.append(label+": "+str(e))
        guests=[v["guest"]["udid"] for v in cases.values() if v["passed"]]
        if len(guests)!=len(set(guests)):errors.append("Actual guest reused")
    else:
        try:
            require(source is not None,"Actual package source proof missing")
            cases["selected-regular-file"]=verify_pack(root,revision,source)
        except Exception as e:cases["selected-regular-file"]={"passed":False,"error":str(e)};errors.append("pack: "+str(e))
    files={}
    for p in sorted(root.rglob("*")):
        if p.is_symlink() or (not p.is_file() and not p.is_dir()):errors.append("Unsafe actual evidence member "+str(p.relative_to(root)))
        elif p.is_file() and p.name!="receipt.json":
            h=hashlib.sha256()
            with p.open("rb") as f:
                for data in iter(lambda:f.read(1024*1024),b""):h.update(data)
            files[p.relative_to(root).as_posix()]=h.hexdigest()
    return dict(format=1,revision=revision,partition=partition,gatePassed=not errors,noncanonical=True,canonicalFrames=0,physicalDevice=False,
                filesPickerSelection=False,hostBuild=build,actualSourceCount=len(source) if source is not None else None,cases=cases,errors=errors,rawFileSHA256=files)

def main():
    p=argparse.ArgumentParser();p.add_argument("--evidence",type=Path,required=True);p.add_argument("--revision",required=True);p.add_argument("--partition",choices=("ui","pack"),required=True)
    a=p.parse_args();r=seal(a.evidence,a.revision,a.partition)
    (a.evidence/"receipt.json").write_text(json.dumps(r,indent=2,sort_keys=True)+"\n")
    print(json.dumps({"gatePassed":r["gatePassed"],"errors":r["errors"]}));return 0 if r["gatePassed"] else 1
if __name__=="__main__":raise SystemExit(main())
