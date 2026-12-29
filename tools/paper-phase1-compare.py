#!/usr/bin/env python3
"""Independent full-frame reference comparison, no registration or scaling.

Inputs: extracted original handover folder and one exported platform evidence
folder. Retain raw screenshots, and distinguish native size mismatch from
strict pixel failure. Diagnostic overlays/delta images are never captures.
"""
import argparse, hashlib, io, json, pathlib, sys
import numpy as np
from PIL import Image, ImageCms
SCREENS=("01","02","09","11.06")
THEMES=("Light","Dark")
BASELINE="0f8d87d446d63b9dc667a1a6edf11a5a48e9c28a"

def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()

def pixels(p):
    with Image.open(p) as im:
        if im.format!="PNG" or getattr(im,"n_frames",1)!=1:
            raise ValueError("Expected an unmodified single PNG frame")
        profile="sRGB chunk" if "srgb" in im.info else "unprofiled"
        if "icc_profile" in im.info:
            profile=ImageCms.getProfileDescription(ImageCms.ImageCmsProfile(io.BytesIO(im.info["icc_profile"]))).strip()
        # No ICC conversion, compositing, masks, geometry fixes or filtering.
        return np.array(im.convert("RGBA")),profile

def compare(expected,actual):
    if expected.shape!=actual.shape:raise ValueError("Raw dimensions differ")
    d=np.abs(expected.astype(np.int16)-actual.astype(np.int16))
    changed=np.any(d!=0,axis=-1)
    row,col=np.where(changed)
    return dict(changedPixels=int(changed.sum()),totalPixels=changed.size,
                maxChannelDelta=int(d.max()),meanAbsChannelDelta=float(d.mean()),
                changedBoundsXYXYExclusive=None if not row.size else [int(col.min()),int(row.min()),int(col.max()+1),int(row.max()+1)]),d

def safe(root,path):
    if not isinstance(path,str):raise ValueError("Missing receipt path")
    p=(root/path).resolve()
    if not p.is_relative_to(root.resolve()):raise ValueError("Path escapes evidence root")
    return p

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("handover",type=pathlib.Path)
    p.add_argument("evidence",type=pathlib.Path)
    p.add_argument("output",type=pathlib.Path,help="New output dir, must not already exist")
    p.add_argument("--self-test",action="store_true",help="Validate comparator maths only (no visual credit)")
    args=p.parse_args()
    if args.self_test:
        z=np.zeros((3,4,4),dtype=np.uint8);a=z.copy();a[2,1,0]=1
        result,_=compare(z,a)
        assert result["changedPixels"]==1 and result["changedBoundsXYXYExclusive"]==[1,2,2,3] and result["maxChannelDelta"]==1
        assert compare(z,z)[0]["changedPixels"]==0
        try: compare(z,z[:,:3]);raise AssertionError("accepted different dimensions")
        except ValueError: pass
        print("SELF-TEST ONLY: comparator counting, bounds and dimension rejection passed")
        return 0
    manifest=json.loads((args.handover/"screens.json").read_text())
    if len(manifest)!=57 or len({x["id"] for x in manifest})!=57:raise ValueError("Original manifest incomplete")
    refs={x["id"]:x for x in manifest if x["id"] in SCREENS}
    receipt=json.loads((args.evidence/"receipt.json").read_text())
    platform=receipt.get("platform")
    native=(platform=="android" and receipt.get("kind") in ("native-emulator","native-physical") and receipt.get("captureMethod") in ("UiAutomation.takeScreenshot","adb exec-out screencap -p")) or (platform=="iphone" and receipt.get("kind") in ("native-simulator","native-physical") and receipt.get("captureMethod") in ("XCUIScreen.main.screenshot","xcrun simctl io screenshot"))
    exact_renderer=receipt.get("kind")=="controlled-app-renderer"
    if not native and not exact_renderer:raise ValueError("Unknown capture provenance")
    if receipt.get("baseline")!=BASELINE:raise ValueError("Wrong baseline")
    if not receipt.get("commit") or not receipt.get("run") or not receipt.get("buildProofSHA256"):raise ValueError("Unattributed source/runner/build")
    args.output.mkdir()
    checks=[]
    rows=receipt.get("rows",[])
    for screen in SCREENS:
        for theme in THEMES:
            ref=refs[screen]["themes"][theme]
            result=dict(screen=screen,theme=theme,reference=ref["reference"],referenceSHA256=ref["sha256"],status="MISSING")
            checks.append(result)
            try:
                sr=safe(args.handover,ref["reference"])
                if sha(sr)!=ref["sha256"]:raise ValueError("Original reference checksum changed")
                expected,color_ref=pixels(sr)
                if [expected.shape[1],expected.shape[0]]!=refs[screen]["px"]:raise ValueError("Reference dimensions changed")
                matches=[x for x in rows if x.get("screen")==screen and x.get("theme")==theme]
                if len(matches)!=1:raise ValueError("Missing or duplicate receipt row")
                row=matches[0]
                if row.get("status")!="CAPTURED":raise ValueError(row.get("reason","No actual frame"))
                dst=safe(args.evidence,row["capture"])
                if sha(dst)!=row["sha256"]:raise ValueError("Capture file changed since receipt")
                hierarchy=safe(args.evidence,row["hierarchy"])
                if sha(hierarchy)!=row["hierarchySHA256"]:raise ValueError("Hierarchy changed since receipt")
                if dst.samefile(sr):raise ValueError("Reference is not a native screenshot")
                actual,color_actual=pixels(dst)
                size=[actual.shape[1],actual.shape[0]]
                if size!=[row["width"],row["height"]]:raise ValueError("Capture dimensions disagree with provenance")
                result.update(capture=row["capture"],captureSHA256=row["sha256"],actualSize=size,
                              referenceSize=refs[screen]["px"],captureColorProfile=color_actual,referenceColorProfile=color_ref,
                              journeyPassed=bool(row.get("journeyPassed")),captureKind=receipt["kind"])
                if expected.shape!=actual.shape:
                    result["status"]="NATIVE_SIZE_MISMATCH" if native else "RENDERER_SIZE_MISMATCH"
                    # No resampling/crop: retain raw files, no metric fabricated.
                    continue
                metric,d=compare(expected,actual);result.update(metric)
                # Separate raw decoded sample values from display-color fidelity.
                result["colorProfileReview"]=color_ref!=color_actual or "unprofiled" in (color_ref,color_actual)
                result["status"]="DIFFERENT" if metric["changedPixels"] else "EXACT_RAW_SAMPLES"
                if sha(dst)==ref["sha256"]:
                    result["review"]="Capture bytes are identical to reference; independently verify genuine native provenance before acceptance."
                stem=screen+"-"+theme
                overlay=(expected.astype(np.uint16)+actual.astype(np.uint16))//2
                Image.fromarray(overlay.astype(np.uint8)).save(args.output/(stem+"-DIAGNOSTIC-overlay.png"))
                Image.fromarray(d[:,:,:3].astype(np.uint8)).save(args.output/(stem+"-DIAGNOSTIC-absolute-rgb-delta.png"))
            except (OSError,ValueError,KeyError,TypeError) as err:
                result.update(status="ERROR",reason=str(err))
    rect_exact=sum(x["status"]=="EXACT_RAW_SAMPLES" for x in checks)
    accepted=(native and bool(receipt.get("evidenceComplete")) and rect_exact==8
              and len(rows)==8 and all(x.get("journeyPassed") and not x.get("review") and not x.get("colorProfileReview") for x in checks))
    report=dict(phase=1,platform=platform,commit=receipt.get("commit"),run=receipt.get("run"),device=receipt.get("device"),os=receipt.get("os"),
                sourceBaseline=BASELINE,captureKind=receipt.get("kind"),method=receipt.get("captureMethod"),captureEvidenceComplete=bool(receipt.get("evidenceComplete")),
                exactRawSampleFrames=rect_exact,expectedFrames=8,nativeExactFrameGate=accepted,
                comparison="Full decoded RGBA samples at original dimensions; no masking, resizing, color conversion or registration. Overlays are diagnostics only.",
                checks=checks)
    with (args.output/"report.json").open("x") as out:json.dump(report,out,indent=2)
    print(json.dumps(report,indent=2))
    return 0 if accepted else 1
if __name__=="__main__":sys.exit(main())
