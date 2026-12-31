#!/usr/bin/env python3
"""Collect unchanged native capture bytes, with their original paths and hashes.

A passing receipt proves eight files and passing native journeys were recorded;
it does not prove reference-frame visual fidelity. Reference PNGs are not
needed or embedded in the CI runner.
"""
import argparse, hashlib, json, os, pathlib, shutil, struct, sys
from paper_iphone_attachment_name import exact_iphone_attachment_name
from paper_iphone_capture_orientation import native_landscape_dimensions
SCREENS = {
    "01": "01-Notes-Home",
    "02": "02-Folders-Library",
    "09": "09-Create-Note",
    "11.06": "11.06-Layers-and-compositing",
}
THEMES = ("Light", "Dark")
BASELINE = "0f8d87d446d63b9dc667a1a6edf11a5a48e9c28a"

def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()

def dimensions(p):
    h = p.read_bytes()[:24]
    if h[:16] != bytes.fromhex("89504e470d0a1a0a0000000d49484452") or len(h)!=24:
        raise ValueError(f"Not a PNG: {p}")
    w,h=struct.unpack(">II",h[16:])
    if not (0<w<=4096 and 0<h<=4096):
        raise ValueError("Capture has unexpected dimensions")
    return w,h

def source(root, platform, theme, screen):
    stem="paper-"+screen
    folder=root/"raw"/theme
    if platform=="android":
        return folder/(stem+".png"), folder/(stem+"-hierarchy.txt")
    manifest=json.loads((folder/"manifest.json").read_text())
    attachments=[a for group in manifest for a in group.get("attachments", [])]
    def get(name, ext):
        matches=[a for a in attachments
                 if a.get("exportedFileName","").endswith(ext)
                 and exact_iphone_attachment_name(a.get("suggestedHumanReadableName",""),name,ext)]
        if len(matches)!=1:
            raise ValueError(f"{theme}, {name}: {len(matches)} exact named attachments")
        file=pathlib.Path(matches[0]["exportedFileName"])
        if file.name!=str(file):
            raise ValueError("Invalid exported attachment name")
        return folder/file
    return get(stem,".png"), get(stem+"-hierarchy",".txt")

def preserve_iphone_diagnostics(root, theme):
    """Retain only explicitly named diagnostic attachments from the actual
    XCTest exporter. Never copy videos or let diagnostics satisfy captures."""
    folder=root/"raw"/theme
    manifest=folder/"manifest.json"
    if not manifest.is_file():
        return []
    results=[]
    for group in json.loads(manifest.read_text()):
        for attachment in group.get("attachments", []):
            name=attachment.get("suggestedHumanReadableName","")
            allowed=any(
                name==prefix or name.startswith(prefix+"_") or name.startswith(prefix+".") or
                exact_iphone_attachment_name(name,prefix,pathlib.Path(attachment["exportedFileName"]).suffix)
                for screen in SCREENS for prefix in (
                    "diagnostic-paper-"+screen+"-route",
                    "diagnostic-paper-"+screen+"-route-hierarchy")
            )
            if not allowed:
                continue
            file=pathlib.Path(attachment["exportedFileName"])
            if file.name!=str(file) or file.suffix not in (".png",".txt"):
                raise ValueError("Unexpected diagnostic attachment path/type")
            src=folder/file
            dst=folder/("diagnostic-"+file.name)
            if dst.exists():
                raise ValueError("Refusing to overwrite a diagnostic attachment")
            shutil.copyfile(src,dst)
            if sha(src)!=sha(dst):
                raise ValueError("Diagnostic changed in transit")
            results.append(dict(theme=theme,label=name,path=str(dst.relative_to(root)),
                                sha256=sha(dst),kind="diagnostic-only"))
    return results

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("root",type=pathlib.Path)
    p.add_argument("--platform",choices=("android","iphone"),required=True)
    p.add_argument("--commit",required=True);p.add_argument("--run",required=True)
    p.add_argument("--device",required=True);p.add_argument("--os",required=True)
    p.add_argument("--build-proof",type=pathlib.Path,required=True)
    p.add_argument("--viewport",required=True)
    a=p.parse_args();root=a.root
    method="UiAutomation.takeScreenshot" if a.platform=="android" else "XCUIScreen.main.screenshot"
    receipt=dict(schema=1,phase=1,baseline=BASELINE,commit=a.commit,run=a.run,
                 platform=a.platform,device=a.device,os=a.os,viewport=a.viewport,
                 kind="native-emulator" if a.platform=="android" else "native-simulator",
                 fixture="paper-phase1-reference-v1",captureMethod=method,rows=[])
    try:
        receipt["buildProofSHA256"]=sha(a.build_proof)
    except OSError as e:
        receipt["buildProofError"]=str(e)
    all_ok="buildProofSHA256" in receipt
    if a.platform=="iphone":
        receipt["diagnostics"]=[]
        for theme in (*THEMES,"compact","custom-folder"):
            try:
                receipt["diagnostics"].extend(preserve_iphone_diagnostics(root,theme))
            except (OSError,ValueError,KeyError,TypeError) as e:
                receipt.setdefault("diagnosticExportErrors",[]).append(dict(theme=theme,error=str(e)))
    for theme in THEMES:
        status=root/"raw"/theme/"status.txt"
        log=root/"raw"/theme/"test.log"
        passed=status.is_file() and status.read_text().strip()=="0" and log.is_file()
        for screen,name in SCREENS.items():
            row=dict(theme=theme,screen=screen,status="MISSING",journeyPassed=passed)
            receipt["rows"].append(row)
            try:
                png,hierarchy=source(root,a.platform,theme,screen)
                actual_orientation={}
                if a.platform=="iphone" and screen=="11.06":
                    w,h,actual_orientation=native_landscape_dimensions(png,hierarchy)
                else:
                    w,h=dimensions(png)
                expected=(1980,891) if screen=="11.06" else (891,1980)
                if ((w>h)!=(screen=="11.06")) or not hierarchy.is_file() or not hierarchy.stat().st_size:
                    raise ValueError("Wrong orientation or missing hierarchy")
                dest=root/"captures"/theme/(name+".png")
                dest.parent.mkdir(parents=True,exist_ok=True)
                if dest.exists():
                    raise ValueError("Refusing to overwrite raw evidence")
                shutil.copyfile(png,dest)
                dst_h=dest.with_suffix(".txt")
                shutil.copyfile(hierarchy,dst_h)
                if sha(dest)!=sha(png) or sha(dst_h)!=sha(hierarchy):
                    raise ValueError("Evidence changed in transit")
                row.update(status="CAPTURED",capture=str(dest.relative_to(root)),
                           original=str(png.relative_to(root)),sha256=sha(dest),
                           width=w,height=h,referenceSize=list(expected),
                           exactFrameDimensions=(w,h)==expected,
                           hierarchy=str(dst_h.relative_to(root)),hierarchySHA256=sha(dst_h),
                           testLogSHA256=sha(log) if log.is_file() else None,**actual_orientation)
            except (OSError,ValueError,KeyError,TypeError) as e:
                row["reason"]=str(e)
            if row["status"]!="CAPTURED" or not passed: all_ok=False
    if len({r.get("sha256") for r in receipt["rows"] if r["status"]=="CAPTURED"})!=8:
        all_ok=False
        receipt["captureUniqueness"]="Missing or duplicate image hashes"
    receipt["evidenceComplete"]=all_ok
    compact=root/"raw"/"compact"
    responsive_status=compact/"status.txt"
    responsive_log=compact/"test.log"
    responsive_passed=(responsive_status.is_file() and responsive_status.read_text().strip()=="0" and responsive_log.is_file())
    receipt["compactLargeTextJourneyPassed"]=responsive_passed
    if responsive_log.is_file():receipt["compactLargeTextLogSHA256"]=sha(responsive_log)
    # This separate noncanonical native test must prove both real folder
    # creation and reloaded custom appearance. No impact on the eight-frame
    # reference matrix or iPhone evidence.
    custom_passed=True
    if a.platform=="android":
        custom=root/"raw"/"custom-folder"
        custom_status=custom/"status.txt"
        custom_log=custom/"test.log"
        custom_proof=custom/"diagnostic-custom-folder-proof.txt"
        custom_passed=(custom_status.is_file() and custom_status.read_text().strip()=="0"
                       and custom_log.is_file() and custom_proof.is_file())
        receipt["customFolderNativeJourneyPassed"]=custom_passed
        if custom_log.is_file():receipt["customFolderNativeLogSHA256"]=sha(custom_log)
        if custom_proof.is_file():receipt["customFolderNativeProofSHA256"]=sha(custom_proof)
    iphone_custom_passed=True
    if a.platform=="iphone":
        custom=root/"raw"/"custom-folder"
        custom_status=custom/"status.txt"
        custom_log=custom/"test.log"
        custom_prefix="diagnostic-paper-02-route-hierarchy_custom-folder-proof"
        custom_proofs=[item for item in receipt.get("diagnostics",[])
                       if item["theme"]=="custom-folder" and
                       (item["label"]==custom_prefix or item["label"].startswith(custom_prefix+"_")
                        or item["label"].startswith(custom_prefix+"."))]
        iphone_custom_passed=(custom_status.is_file() and custom_status.read_text().strip()=="0"
                              and custom_log.is_file() and len(custom_proofs)==1)
        receipt["iphoneCustomFolderNativeJourneyPassed"]=iphone_custom_passed
        if custom_log.is_file():receipt["iphoneCustomFolderNativeLogSHA256"]=sha(custom_log)
        if len(custom_proofs)==1:receipt["iphoneCustomFolderNativeProofSHA256"]=custom_proofs[0]["sha256"]
    receipt["nativeFunctionalGate"]=all_ok and responsive_passed and custom_passed and iphone_custom_passed
    receipt["visualFidelity"]="NOT EVALUATED"
    with (root/"receipt.json").open("x") as f: json.dump(receipt,f,indent=2)
    print(json.dumps(receipt,indent=2))
    return 0 if all_ok and responsive_passed and custom_passed and iphone_custom_passed else 1
if __name__=="__main__":sys.exit(main())
