#!/usr/bin/env python3
"""Collect untouched native per-batch capture bytes; no visual parity claim."""
import argparse,hashlib,json,pathlib,shutil,struct,sys,importlib.util
from paper_iphone_native_status import native_iphone_pass
from paper_iphone_attachment_name import exact_iphone_attachment_name
from paper_iphone_capture_orientation import native_landscape_dimensions
THEMES=("Light","Dark")
BASELINE="0f8d87d446d63b9dc667a1a6edf11a5a48e9c28a"

def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def dimensions(p):
    h=p.read_bytes()[:24]
    if h[:16]!=bytes.fromhex("89504e470d0a1a0a0000000d49484452") or len(h)!=24:raise ValueError("Invalid raw PNG")
    w,h=struct.unpack(">II",h[16:])
    if not(0<w<=4096 and 0<h<=4096):raise ValueError("Invalid raw dimensions")
    return w,h

def manifest_attachments(folder):
    data=json.loads((folder/"manifest.json").read_text())
    return [item for group in data for item in group.get("attachments",[])]

def exact_attachment(folder,name,ext):
    candidates=[x for x in manifest_attachments(folder)
                if x.get("exportedFileName","").endswith(ext)
                and exact_iphone_attachment_name(x.get("suggestedHumanReadableName",""),name,ext)]
    if len(candidates)!=1:raise ValueError(f"{name}: {len(candidates)} genuine named attachments")
    f=pathlib.Path(candidates[0]["exportedFileName"])
    if f.name!=str(f):raise ValueError("Unexpected attachment path")
    return folder/f

def raw_capture(folder,platform,screen):
    stem="paper-"+screen
    if platform=="android":return folder/(stem+".png"),folder/(stem+"-hierarchy.txt")
    return exact_attachment(folder,stem,".png"),exact_attachment(folder,stem+"-hierarchy",".txt")

def copy_exact(src,dest):
    dest.parent.mkdir(parents=True,exist_ok=True)
    if dest.exists():raise ValueError("Refusing to overwrite real native evidence")
    shutil.copyfile(src,dest)
    if sha(src)!=sha(dest):raise ValueError("Evidence altered in transit")

def native_pass(folder,platform):
    log=folder/"test.log";status=folder/"status.txt"
    if platform=="iphone":return native_iphone_pass(folder)
    return log.is_file() and status.is_file() and status.read_text().strip()=="0" and "OK (1 test)" in log.read_text(errors="replace")

def proof(folder,platform,label):
    if platform=="android":return folder/("diagnostic-"+label+"-proof.txt")
    return exact_attachment(folder,"diagnostic-paper-"+label+"-proof",".txt")

def preserve_diagnostics(folder,root):
    if not (folder/"manifest.json").is_file():return []
    output=[]
    for a in manifest_attachments(folder):
        name=a.get("suggestedHumanReadableName","")
        f=pathlib.Path(a.get("exportedFileName",""))
        if not name.startswith("diagnostic-paper-") or f.suffix not in (".txt",".png"):continue
        if f.name!=str(f):raise ValueError("Unexpected diagnostic filename")
        src=folder/f;dest=folder/("diagnostic-"+f.name)
        copy_exact(src,dest)
        output.append(dict(label=name,path=str(dest.relative_to(root)),sha256=sha(dest),kind="diagnostic-only"))
    return output

def verify_export_proof(folder,platform):
    """Actual private export copies produced by native explicit Share actions."""
    manifest=folder/"diagnostic-share-export-manifest.json"
    entries=json.loads(manifest.read_text())
    expected={"diagnostic-export-Product-Roadmap."+ext for ext in ("pdf","txt","png","md")}
    expected.add("diagnostic-export-A-river-in-bloom.pdf")
    if not isinstance(entries,list) or len(entries)!=len(expected) or {x["name"] for x in entries}!=expected:
        raise ValueError("Missing exact genuine native format/image export bytes")
    for e in entries:
        f=folder/e["name"]
        if f.name!=e["name"] or not f.is_file() or f.is_symlink() or f.stat().st_size!=e["bytes"] or sha(f)!=e["sha256"]:
            raise ValueError("Actual export byte hash/size mismatch: "+e["name"])
        raw=f.read_bytes()
        if f.suffix==".pdf" and not raw.startswith(b"%PDF-"):raise ValueError("Invalid native PDF")
        if f.suffix==".png":dimensions(f)
        if f.suffix in (".txt",".md") and ("Product Roadmap" not in raw.decode("utf-8") or "Before we ship" not in raw.decode("utf-8")):
            raise ValueError("Actual exported note text not present")
    if platform=="iphone":
        validation=folder/"diagnostic-share-export-validation.txt"
        if not validation.is_file() or "Actual PDFKit/ImageIO validation PASS" not in validation.read_text():
            raise ValueError("Independent actual PDFKit/ImageIO export validation missing")
    return dict(exportManifestSHA256=sha(manifest),actualExports=entries)

def verify_c_launcher_retry(folder,theme,case):
    """Verify the only permitted retry: failed pre-viewport official launcher
    ANR, exact old guest destroyed, distinct new boot. Never retry an app action."""
    import re
    files={name:folder/("diagnostic-avd-retry-first-"+name+".txt")
           for name in ("focus","window","last-anr","identity","teardown","emulator","packages")}
    # A normal one-guest case has no retry record. A partial/invalid apparent
    # retry cannot be used to accept a subsequent native case.
    def kv(p):
        rows=p.read_text().splitlines();pairs=[x.split("=",1) for x in rows if "=" in x]
        if len(rows)!=len(pairs) or len({x[0] for x in pairs})!=len(rows):
            raise ValueError("Malformed actual launcher retry identity")
        return dict(pairs)
    new_ready=folder/"diagnostic-avd-readiness.txt"
    if not any(f.exists() for f in files.values()):
        if new_ready.is_file() and kv(new_ready).get("preflightAttempt")=="2":
            raise ValueError("Missing actual failed first guest retry proof")
        return None
    focus=files["focus"].read_text();window=files["window"].read_text();anr=files["last-anr"].read_text()
    expected_focus=r"[ \t]*mCurrentFocus=Window\{[^}]*[ \t]Application Not Responding: com[.]google[.]android[.]apps[.]nexuslauncher\}"
    current=re.findall(r"^[ \t]*mCurrentFocus=Window\{[^}]+\}[ \t]*$",window,re.M)
    if (len(current)!=1 or not re.fullmatch(expected_focus,current[0].rstrip()) or
        "Application Not Responding: com.google.android.apps.nexuslauncher}" not in focus or
        any(not x.startswith("before-viewport ") for x in focus.splitlines()) or
        "Reason: Input dispatching timed out (Application does not have a focused window)." not in anr or
        not re.search(r"topResumedActivity=ActivityRecord\{[^}]*com[.]google[.]android[.]apps[.]nexuslauncher/[.]NexusLauncherActivity",anr) or
        not re.search(r"Application at fault: ActivityRecord\{[^}]*com[.]google[.]android[.]apps[.]nexuslauncher/[.]NexusLauncherActivity",window)):
        raise ValueError("Actual pre-viewport external launcher ANR not independently verified")
    packages=files["packages"].read_text().splitlines()
    if ("package:com.google.android.apps.nexuslauncher" not in packages or
        any(x in packages for x in ("package:com.grapsee.notes","package:com.grapsee.notes.test"))):
        raise ValueError("Actual first guest must not contain either app APK")
    new_focus=folder/"diagnostic-avd-launcher-focus.txt";observations=new_focus.read_text().splitlines()
    before=[x for x in observations if x.startswith("before-viewport ")]
    after=[x for x in observations if x.startswith("after-install ")]
    launcher=r"(?:before-viewport|after-install) +mCurrentFocus=Window\{[^}]*[ \t]com[.]google[.]android[.]apps[.]nexuslauncher/[^}]+\}"
    if (observations!=before+after or len(before)<3 or len(after)<3 or
        any(not re.fullmatch(launcher,x) for x in before[-3:]+after[-3:])):
        raise ValueError("Actual second guest stable native launcher not proven before viewport and after install")
    order=("writing","attachments","scanner","scan-review","templates","share")
    if case=="compact":label="compact";serial="emulator-5580"
    else:
        label=theme+"-"+case
        serial="emulator-"+str(5556+2*(order.index(case)+(0 if theme=="Light" else 6)))
    avd="paper-batch-c-"+label
    old=kv(files["identity"]);stopped=kv(files["teardown"])
    new_identity=folder/"diagnostic-avd-boot-identity.txt";new_end=folder/"diagnostic-avd-teardown.txt"
    new=kv(new_identity);ready=kv(new_ready);end=kv(new_end)
    boot_id=r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"
    if (any(x.get("avd")!=avd or x.get("serial")!=serial for x in (old,stopped,new,ready,end)) or
        any(x.get("SDK")!="35" or x.get("boot")!="1" for x in (old,new,ready)) or
        not re.fullmatch(boot_id,old.get("bootId","")) or not re.fullmatch(boot_id,new.get("bootId","")) or
        old["bootId"]==new["bootId"] or stopped.get("bootId")!=old["bootId"] or end.get("bootId")!=new["bootId"] or
        ready.get("bootId")!=new["bootId"] or ready.get("preflightAttempt")!="2" or
        stopped.get("phase")!="launcher-before-viewport" or
        any(not re.fullmatch(r"[1-9][0-9]*",x.get("pid","")) or
            any(x.get(k)!="true" for k in ("processStopped","avdmanagerDeleteSucceeded","avdFilesAbsent")) for x in (stopped,end))):
        raise ValueError("Not the same actual stopped old guest and distinctly booted new official guest")
    expected_size="720x1280" if case=="compact" else "891x1980"
    if (ready.get("size") not in ("Override size: "+expected_size,"Physical size: "+expected_size) or
        ready.get("density") not in ("Override density: 360","Physical density: 360") or
        ready.get("font")!=("1.5" if case=="compact" else "1.0") or
        not any(k in ready.get("fingerprint","") for k in ("sdk_gphone","generic"))):
        raise ValueError("Actual retried official guest viewport/readiness not proven")
    if "androidboot.qemu.avd_name="+avd not in files["emulator"].read_text(errors="replace"):
        raise ValueError("Actual failed old emulator log unavailable")
    return dict(reason="external Pixel Launcher ANR before viewport/install/instrumentation",oldBootId=old["bootId"],newBootId=new["bootId"],
                firstRawSHA256={name:sha(p) for name,p in files.items()},newBootIdentitySHA256=sha(new_identity),
                newReadinessSHA256=sha(new_ready),newLauncherFocusSHA256=sha(new_focus),newTeardownSHA256=sha(new_end))

def verify_c_scan_cleanup(folder,theme):
    """Actual current scanner input/durable PDF and same fresh guest cleanup.
    No production permission is requested, and a refused local source
    deletion is acceptable only after the real functional test and verified
    destruction of that exact disposable AVD, never a user's file."""
    import re
    def fields(p):
        lines=p.read_text().splitlines();pairs=[x.split("=",1) for x in lines if "=" in x]
        if len(pairs)!=len(lines) or len({p[0] for p in pairs})!=len(lines):
            raise ValueError("Malformed actual AVD evidence")
        return dict(pairs)
    readiness=folder/"diagnostic-avd-readiness.txt";teardown=folder/"diagnostic-avd-teardown.txt"
    ready,end=fields(readiness),fields(teardown)
    avd="paper-batch-c-"+theme+"-scan-review";serial={"Light":"emulator-5562","Dark":"emulator-5574"}[theme]
    if (ready.get("avd")!=avd or ready.get("serial")!=serial or ready.get("SDK")!="35" or ready.get("boot")!="1" or
        ready.get("size") not in ("Override size: 891x1980","Physical size: 891x1980") or
        ready.get("density") not in ("Override density: 360","Physical density: 360") or ready.get("font")!="1.0" or
        not any(k in ready.get("fingerprint","") for k in ("sdk_gphone","generic"))):
        raise ValueError("Exact fresh native scanner guest readiness missing")
    if (end.get("avd")!=avd or end.get("serial")!=serial or not re.fullmatch(r"[1-9][0-9]*",end.get("pid","")) or
        any(end.get(k)!="true" for k in ("processStopped","avdmanagerDeleteSucceeded","avdFilesAbsent"))):
        raise ValueError("Exact native scanner guest teardown/delete not independently verified")
    cleanup=folder/"diagnostic-scan-gallery-cleanup.json";data=json.loads(cleanup.read_text())
    sources=data.get("sources")
    if data.get("functionalVerified") is not True or not isinstance(sources,list) or len(sources)!=2:
        raise ValueError("Actual final scanner functional/source cleanup proof missing")
    token=None;uris=set();hashes=[];results=[]
    for i,item in enumerate(sources,1):
        match=re.fullmatch(r"GrapseePaperC-([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})-page-"+str(i)+r"\.png",item.get("name",""))
        uri=item.get("uri","");digest=item.get("inputSHA256","")
        if (not match or (token is not None and match[1]!=token) or
            not re.fullmatch(r"content://media/(?:external|external_primary)/images/media/[0-9]+",uri) or uri in uris or
            not re.fullmatch(r"[0-9a-f]{64}",digest)):
            raise ValueError("Cleanup source is not the exact distinct synthetic scanner input")
        token=match[1];uris.add(uri);hashes.append(digest)
        choice=folder/f"diagnostic-gallery-selection-{i}-proof.txt"
        if ("exact file="+item["name"]+";" not in choice.read_text() or
            "real ACTION_CLICK; actual foreground scanner returned" not in choice.read_text()):
            raise ValueError("Actual native exact scanner file choice missing")
        exact=[f for f in folder.glob("diagnostic-gallery-exact-page-*-proof.txt") if "input sha="+digest+" " in f.read_text()]
        if len(exact)!=1:raise ValueError("Actual normalized scanner source bytes proof missing")
        result=item.get("result")
        if result=="deleted":
            if type(item.get("deletedRows")) is not int or item["deletedRows"]!=1:
                raise ValueError("Exact scanner input deletion not verified")
        elif result=="provider-denied-disposable-teardown-required":
            if item.get("actualError")!="com.grapsee.notes has no access to "+uri:
                raise ValueError("Unexpected scanner cleanup exception")
        else:raise ValueError("Actual scanner source cleanup failed")
        results.append(result)
    if len(set(hashes))!=2:raise ValueError("Scanner requires distinct genuine document images")
    if "Input sha256="+",".join(hashes) not in (folder/"diagnostic-scan-review-functional-proof.txt").read_text():
        raise ValueError("Actual completed scanner proof not linked to both original sources")
    pdf=folder/"diagnostic-scan-Imported-scan-proof.pdf";raw=pdf.read_bytes()
    native=folder/"diagnostic-scan-Imported-scan-proof-bytes-proof.txt"
    if (len(raw)<5 or not raw.startswith(b"%PDF-") or
        f"Exact native scan PDF bytes={len(raw)}, pages=2, sha256={sha(pdf)};" not in native.read_text() or
        "persisted real SCAN attachment ID=" not in native.read_text()):
        raise ValueError("Actual persisted two-page native PDF bytes/proof missing")
    return dict(cleanupSHA256=sha(cleanup),actualSourceCleanupResults=results,
                avdReadinessSHA256=sha(readiness),avdTeardownSHA256=sha(teardown),
                actualSourceInputSHA256=hashes,actualPDFSHA256=sha(pdf),actualPDFBytes=len(raw),nativePDFProofSHA256=sha(native))

def verify_durable_d(folder,platform,case):
    script=pathlib.Path(__file__).with_name("paper-d-native-proof.py")
    spec=importlib.util.spec_from_file_location("paper_d_native_proof",script)
    if spec is None or spec.loader is None:raise ValueError("Missing independent D native proof validator")
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
    try:return module.verify(folder,platform,case)
    except AssertionError as e:raise ValueError("Actual D persisted notebook/OS evidence failed: "+repr(e)) from e

def verify_drawing_mp4(folder,platform):
    file=folder/"diagnostic-real-export.mp4"
    data=file.read_bytes()
    if len(data)<1024 or data[4:8]!=b"ftyp":raise ValueError("Actual native drawing MP4 not present")
    result={"drawingMP4SHA256":sha(file),"drawingMP4Bytes":len(data)}
    if platform=="iphone":
        observed=folder/"diagnostic-drawing-export-manifest.json"
        validation=folder/"diagnostic-drawing-export-validation.json"
        m=json.loads(observed.read_text());v=json.loads(validation.read_text())
        if m["sha256"]!=result["drawingMP4SHA256"] or v["sha256"]!=m["sha256"] or m["bytes"]!=len(data) or v["bytes"]!=len(data):
            raise ValueError("Actual native MP4 observer/AVFoundation byte identity mismatch")
        if (v["width"],v["height"],v["frames"])!=(1920,1080,10) or abs(v["fps"]-15)>.1 or abs(v["duration"]-10/15)>.075:
            raise ValueError("Actual native AVFoundation dimensions/encoded samples/timing mismatch")
        result.update(drawingMP4NativeValidationSHA256=sha(validation),drawingMP4ObserverSHA256=sha(observed))
    else:
        # Android's true timeline includes each scene's regular 12fps grid
        # AND its actual persisted clip boundaries. Verify the independent
        # MediaExtractor observation against this exact variable-time plan.
        validation=folder/"diagnostic-drawing-export-validation.json"
        v=json.loads(validation.read_text())
        if v["sha256"]!=result["drawingMP4SHA256"] or v["bytes"]!=len(data):
            raise ValueError("Actual Android native MP4/MediaExtractor byte identity mismatch")
        if (v["width"],v["height"],v["trackCount"],v["videoMime"],v["sourceFrameCount"],v["configuredRate"])!=(1920,1080,1,"video/avc",8,12) or v["nativeDecodedNonblank"] is not True:
            raise ValueError("Wrong actual Android encoded video track/decoded fixture")
        expected=[];offset=0;clips=0
        for scene in v["scenes"]:
            d=scene["durationMs"];starts=scene["clipStartMs"]
            if type(d) is not int or not 0<d<=120000 or not starts or any(type(t) is not int or not 0<=t<d for t in starts):
                raise ValueError("Invalid actual declared source timing")
            clips+=len(starts)
            grid=[i*1000//12 for i in range((d*12+999)//1000)]
            expected.extend((offset+t)*1000 for t in sorted(set(grid+starts)));offset+=d
        actual=v["actualPresentationUs"];empty=v["emptyTerminalMarkersUs"]
        if clips!=8 or offset!=v["sourceDurationMs"] or not expected or v["expectedPresentationUs"]!=expected or len(actual)!=len(expected) or actual!=sorted(set(actual)) or any(type(t) is not int for t in actual) or any(abs(a-b)>1000 for a,b in zip(expected,actual)):
            raise ValueError("Actual Android native video sample count or variable timestamps mismatch")
        if len(empty)>1 or any(type(t) is not int or abs(t-offset*1000)>1000 for t in empty):
            raise ValueError("Unexpected empty native encoded video sample")
        if abs(v["actualDurationMs"]-offset)>2 or abs(v["actualTrackDurationUs"]-offset*1000)>2000:
            raise ValueError("Actual Android native video duration mismatch")
        result.update(drawingMP4NativeValidationSHA256=sha(validation),drawingMP4ActualEncodedSamples=len(actual),drawingMP4ActualDurationMs=v["actualDurationMs"])
    return result

def verify_drawing_export_only(folder,platform):
    """Require both real native output files, independent timing and PNG source-pixel proof."""
    if platform!="android":raise ValueError("Android-only actual export proof")
    result=verify_drawing_mp4(folder,platform)
    file=folder/"diagnostic-real-export.png";validation=folder/"diagnostic-drawing-png-export-validation.json"
    v=json.loads(validation.read_text());data=file.read_bytes()
    source=pathlib.Path(__file__).resolve().parent.parent/"android/app/src/androidTest/assets/paper-drawing-qa-transfer-scene.jpg"
    import re,math
    uuid=r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"
    video=json.loads((folder/"diagnostic-drawing-export-validation.json").read_text())
    if not re.fullmatch(r"GrapseePaperMP4-"+uuid+r"\.mp4",video["nativeSelectedName"]):
        raise ValueError("Invalid actual unique native MP4 filename")
    if (v["name"]!=file.name or not re.fullmatch(r"GrapseePaperPNG-"+uuid+r"\.png",v["nativeSelectedName"]) or
        v["sha256"]!=sha(file) or v["bytes"]!=len(data) or len(data)<1024 or dimensions(file)!=(1920,1080) or
        (v["width"],v["height"])!=(1920,1080) or v["sourceObjectSHA256"]!=sha(source) or
        not re.fullmatch(r"[0-9a-f]{64}",v["documentSHA256"]) or not v["activeFrameId"] or
        v["nativeDecodedNonblank"] is not True or v["unchangedPersistedSource"] is not True or v["sourceSampleCount"]!=64 or
        type(v["sourcePixelMAE"]) not in (float,int) or not math.isfinite(v["sourcePixelMAE"]) or not 0<=v["sourcePixelMAE"]<18):
        raise ValueError("Invalid actual native PNG byte identity or active source pixel/unchanged model proof")
    result.update(drawingPNGSHA256=sha(file),drawingPNGBytes=len(data),drawingPNGNativeValidationSHA256=sha(validation),
        drawingPNGSourceSHA256=v["sourceObjectSHA256"],drawingPNGSourceSamples=v["sourceSampleCount"],drawingPNGSourceMAE=v["sourcePixelMAE"])
    return result

def verify_drawing_malformed_gdraw(folder,platform):
    # Only the explicit Android I noncanonical import-confirmation-owner
    # journey. Genuine raw originals, live model, current native error and
    # unchanged complete valid continuation are mandatory before strict seal.
    if platform!="android":raise ValueError("Malformed GDRAW proof belongs to Android native import only")
    script=pathlib.Path(__file__).with_name("verify-malformed-gdraw-native-proof.py")
    spec=importlib.util.spec_from_file_location("verify_malformed_gdraw_native_proof",script)
    if spec is None or spec.loader is None:raise ValueError("Missing actual malformed GDRAW proof verifier")
    try:
        module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
        return module.verify(folder)
    except Exception as e:raise ValueError("Actual malformed GDRAW native proof failed: "+str(e)) from e

def applicable_journeys(journeys,platform,full_batch):
    # Every canonical screen remains mandatory on both platforms. Only
    # explicitly noncanonical supplementary cases may be platform-specific.
    if platform not in {"android","iphone"}:raise ValueError("Unknown native platform")
    known={"android","iphone"};cases=set();result=[]
    for journey in journeys:
        case=journey["case"]
        if case in cases:raise ValueError("Duplicate native case")
        cases.add(case)
        platforms=journey.get("platforms")
        if platforms is not None:
            if journey["screens"] or not isinstance(platforms,list) or not platforms or len(set(platforms))!=len(platforms) or not set(platforms)<=known:
                raise ValueError("Invalid platform-specific noncanonical case")
            if platform not in platforms:continue
        result.append(journey)
    if sorted(full_batch)!=sorted([screen for j in result for screen in j["screens"]]):
        raise ValueError("Canonical screen coverage changed")
    return result

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("root",type=pathlib.Path);p.add_argument("--registry",type=pathlib.Path,required=True)
    p.add_argument("--scope",required=True);p.add_argument("--platform",choices=("android","iphone"),required=True)
    p.add_argument("--commit",required=True);p.add_argument("--run",required=True);p.add_argument("--device",required=True)
    p.add_argument("--os",required=True);p.add_argument("--viewport",required=True);p.add_argument("--build-proof",type=pathlib.Path,required=True)
    p.add_argument("--cases",help="Optional comma-separated exact case names for independent native partitions")
    p.add_argument("--no-compact",action="store_true",help="Compact is independently covered by another partition")
    p.add_argument("--group",help="Exact independent partition label, not scope completion")
    a=p.parse_args();root=a.root;root.mkdir(parents=True,exist_ok=True)
    registry=json.loads(a.registry.read_text());full_batch=registry["batches"][a.scope]["ids"]
    all_journeys=applicable_journeys(registry["nativeJourneys"][a.scope],a.platform,full_batch)
    selected=set(a.cases.split(",")) if a.cases else {j["case"] for j in all_journeys}
    assert selected and selected <= {j["case"] for j in all_journeys}
    journeys=[j for j in all_journeys if j["case"] in selected]
    batch=[id for j in journeys for id in j["screens"]]
    partition=selected!={j["case"] for j in all_journeys} or a.no_compact
    if partition and not a.group:raise ValueError("Partition requires explicit group label")
    if a.group and not partition:raise ValueError("Group label cannot turn a full scope into false partial evidence")
    records={r["id"]:r for r in registry["records"] if r["id"] in batch}
    assert set(records)==set(batch)
    receipt=dict(schema=1,task="paper-native-batch",scope=a.scope,baseline=BASELINE,registrySHA256=sha(a.registry),commit=a.commit,run=a.run,platform=a.platform,device=a.device,os=a.os,viewport=a.viewport,
                 kind="native-emulator" if a.platform=="android" else "native-simulator",
                 captureMethod="UiAutomation.takeScreenshot" if a.platform=="android" else "XCUIScreen.main.screenshot",
                 fixture=("paper-drawing-native-reference-v1" if a.scope in {"E","F","G","H","I"} else "paper-batch-"+a.scope.lower()+"-reference-v1"),rows=[],journeys=[],diagnostics=[])
    if a.build_proof.is_file():
        receipt["buildProofSHA256"]=sha(a.build_proof)
    build_ok=bool(receipt.get("buildProofSHA256")) and ("sha="+a.commit) in a.build_proof.read_text()
    for theme in THEMES:
        for j in journeys:
            folder=root/"raw"/(theme+"-"+j["case"])
            passed=native_pass(folder,a.platform)
            result=dict(theme=theme,case=j["case"],passed=False,
                        testLogSHA256=sha(folder/"test.log") if (folder/"test.log").is_file() else None)
            try:
                pr=proof(folder,a.platform,j["proof"])
                if not pr.is_file() or pr.stat().st_size==0:raise ValueError("Missing actual functional proof")
                result.update(proofSHA256=sha(pr))
                if j.get("requiresExportBytes"):result.update(verify_export_proof(folder,a.platform))
                if j.get("requiresDurableNotebook"):result["durableNativeProof"]=verify_durable_d(folder,a.platform,j["case"])
                if j.get("requiresDrawingExportBytes"):result.update(verify_drawing_export_only(folder,a.platform))
                if a.scope=="I" and a.platform=="android" and j["case"]=="import-confirmation-owner":
                    result.update(verify_drawing_malformed_gdraw(folder,a.platform))
                if a.scope=="C" and a.platform=="android":
                    retry=verify_c_launcher_retry(folder,theme,j["case"])
                    if retry is not None:result["nativeLauncherPreflightRetry"]=retry
                    if j["case"]=="scan-review":result["nativeScanCleanupProof"]=verify_c_scan_cleanup(folder,theme)
                if a.scope in {"E","F","G","H","I"} and j["case"]=="11.19":result.update(verify_drawing_mp4(folder,a.platform))
                result["passed"]=passed
            except (OSError,ValueError,KeyError,TypeError) as e:result["reason"]=str(e)
            receipt["journeys"].append(result)
            for screen in j["screens"]:
                ref=records[screen]
                # A raw capture and green test log are diagnostic only until every
                # required independently verified functional proof passes.
                row=dict(screen=screen,theme=theme,case=j["case"],status="MISSING",journeyPassed=result["passed"],
                         referenceSHA256=ref["lightAndDark"][theme]["sha256"])
                receipt["rows"].append(row)
                try:
                    img,h=raw_capture(folder,a.platform,screen)
                    actual_orientation={}
                    if a.platform=="iphone" and ref["orientation"]=="landscape":
                        w,height,actual_orientation=native_landscape_dimensions(img,h)
                    else:
                        w,height=dimensions(img)
                    orientation_ok=(w>height)==(ref["orientation"]=="landscape")
                    if not orientation_ok or not h.is_file() or not h.stat().st_size:raise ValueError("Wrong orientation or no actual hierarchy")
                    dest=root/"captures"/theme/pathlib.Path(ref["lightAndDark"][theme]["reference"]).name
                    copy_exact(img,dest);copy_exact(h,dest.with_suffix(".txt"))
                    row.update(status="CAPTURED",width=w,height=height,referenceSize=ref["referenceDimensions"],
                               exactFrameDimensions=[w,height]==ref["referenceDimensions"],capture=str(dest.relative_to(root)),
                               sha256=sha(dest),hierarchy=str(dest.with_suffix(".txt").relative_to(root)),hierarchySHA256=sha(dest.with_suffix(".txt")),
                               original=str(img.relative_to(root)),testLogSHA256=result["testLogSHA256"],**actual_orientation)
                except (OSError,ValueError,KeyError,TypeError) as e:row["reason"]=str(e)
            if a.scope=="D":
                for row in receipt["rows"]:
                    if row.get("screen")=="19":row["referenceStateDifference"]="Actual OS-confirmed future local reminder; no fabricated historical delivery, collaboration or completion events"
                    if row.get("screen")=="17":row["referenceStateDifference"]="No automatic permanent deletion authorized; actual elapsed retention and explicit deletion only"
                    if row.get("screen")=="23":row["referenceStateDifference"]="Actual future local date; no device clock override"
            if a.platform=="iphone":
                try:receipt["diagnostics"].extend(preserve_diagnostics(folder,root))
                except (OSError,ValueError,KeyError,TypeError) as e:receipt.setdefault("diagnosticErrors",[]).append(str(e))
    if not a.no_compact:
        compact=root/"raw"/"compact"
        compact_result=dict(case="compact",passed=False,testLogSHA256=sha(compact/"test.log") if (compact/"test.log").is_file() else None)
        try:
            pr=proof(compact,a.platform,"compact-functional")
            if not pr.is_file() or pr.stat().st_size==0:raise ValueError("No actual compact proof")
            compact_result.update(proofSHA256=sha(pr))
            if a.scope=="D":compact_result["durableNativeProof"]=verify_durable_d(compact,a.platform,"compact")
            if a.scope=="C" and a.platform=="android":
                retry=verify_c_launcher_retry(compact,"Light","compact")
                if retry is not None:compact_result["nativeLauncherPreflightRetry"]=retry
            compact_result["passed"]=native_pass(compact,a.platform)
        except (OSError,ValueError,KeyError,TypeError) as e:compact_result["reason"]=str(e)
        receipt["journeys"].append(compact_result)
        if a.platform=="iphone":
            try:receipt["diagnostics"].extend(preserve_diagnostics(compact,root))
            except (OSError,ValueError,KeyError,TypeError) as e:receipt.setdefault("diagnosticErrors",[]).append(str(e))
    expected=2*len(batch);captured=[r for r in receipt["rows"] if r["status"]=="CAPTURED"]
    unique=len({r["sha256"] for r in captured})==expected
    receipt["expectedFrames"]=expected;receipt["actualCaptureCount"]=len(captured)
    receipt["evidenceComplete"]=build_ok and len(captured)==expected and unique and all(r["journeyPassed"] for r in captured)
    receipt["nativeFunctionalGate"]=receipt["evidenceComplete"] and all(x["passed"] for x in receipt["journeys"])
    if partition:
        receipt.update(group=a.group,groupCases=[j["case"] for j in journeys],groupIncludesCompact=not a.no_compact,
                       fullScopeExpectedFrames=2*len(full_batch),groupEvidenceComplete=receipt["evidenceComplete"],
                       groupFunctionalGate=receipt["nativeFunctionalGate"])
        # A successful partition is not a successful scope. This asymmetry
        # is intentional: only independent aggregation may establish all 18.
        receipt["evidenceComplete"]=False;receipt["nativeFunctionalGate"]=False
    receipt["visualFidelity"]="NOT EVALUATED; raw PNG comparisons independent"
    with (root/"receipt.json").open("x") as f:json.dump(receipt,f,indent=2)
    print(json.dumps(receipt,indent=2))
    return 0 if (receipt.get("groupFunctionalGate",False) if partition else receipt["nativeFunctionalGate"]) else 1
if __name__=="__main__":sys.exit(main())
