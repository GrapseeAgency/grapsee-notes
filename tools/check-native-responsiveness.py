#!/usr/bin/env python3
"""Audit existing Android native receipts and optional gfxinfo framestats.

No ADB invocation, APK installation, CI, or network. A passed route is not a
performance measurement. Optional framestats must come from a controlled
interaction interval on the exact artifact/device under test; this script
cannot authenticate their provenance. Never equate frame latency with FPS or
prove physical-device responsiveness from simulator measurements.
"""
import argparse
import csv
import hashlib
import json
import math
from pathlib import Path
import re
import sys

THEMES = ("light", "dark")
ROUTES = ("editor","checklist","search","tags","collection","favorites","create-folder","detail","more")
AUDITS = (
    "nativeRepeatedTextSelectionAndWritingViewport",
    "nativeChecklistIntroductionBlankTaskRemovalAndFocusContinuation",
    "nativeStructuralSlashUndoAndRealListCalloutContinuation",
    "nativeLinkPromptIndentAndCodeBlockPersistActualFormatting",
    "nativeCaretHeightContractsExpandsAndRepeats",
)
AUDITS_V2 = AUDITS + (
    "nativeCategorizedPreviewsApplyActualSelectedText",
    "nativeHeadingBoldReturnAndChecklistExitBecomeNormalProse",
    "nativeLongDocumentTypingAndNavigationResponsiveness",
)

AUDITS_V3 = AUDITS_V2 + (
    "nativeBlankSaveAcknowledgesThenCommitsExactlyOneAndUnchangedSaveExits",
    "nativeCoverThemeCustomPenOpeningLeadAndReopen",
    "nativeTemplatesAreEditableAndReplacementRequiresExplicitConfirmation",
    "nativeEightRecentNotesAndActualHorizontalReturn",
)
AUDITS_V4 = AUDITS_V3 + (
    "nativeChecklistSaveUsesSameWideHitTargetAndActualBlankValidation",
    "nativeMoreAndInsertExposeRealPersonalizationIconsAndRoutes",
    "nativeCustomCoverSelectionCancelApplyPersist",
    "nativeAllTwentyCoversThemesAndTemplateIconsAreReachable",
)
AUDITS_V5=AUDITS_V4+(
    "nativeSelectionToolbarReportsActualAppliedMixedAndUnstyledText",
    "nativeUndoRestoresActualTitleAndClearsObsoleteBlankSaveFeedback",
    "nativeManualRgbColorMixerChangesActualDraftAndSecondaryIconsWork",
)
AUDITS_V6=AUDITS_V5+(
    "nativeBlankSaveDraftKeepsRecoveryAndNoFabricatedNote",
    "nativeFirstViewportShowsArtworkGalleryAndDirectManualColorEditors",
    "nativeHomeScanStartsExistingScannerAndCancelKeepsDraft",
)
PERSONALIZATION_FRAMES={
    "nativeCoverThemeCustomPenOpeningLeadAndReopen":("native-personalized-writing","native-personalized-detail"),
    "nativeTemplatesAreEditableAndReplacementRequiresExplicitConfirmation":("native-template-checklist",),
    "nativeEightRecentNotesAndActualHorizontalReturn":("native-recent-first-three","native-recent-next-three","native-recent-final-two"),
}
PERSONALIZATION_FRAMES_V4={**PERSONALIZATION_FRAMES,
    "nativeEightRecentNotesAndActualHorizontalReturn":PERSONALIZATION_FRAMES["nativeEightRecentNotesAndActualHorizontalReturn"]+("native-recent-ninth-detail",),
    "nativeBlankSaveAcknowledgesThenCommitsExactlyOneAndUnchangedSaveExits":("native-save-blank-note",),
    "nativeChecklistSaveUsesSameWideHitTargetAndActualBlankValidation":("native-save-blank-checklist",),
    "nativeMoreAndInsertExposeRealPersonalizationIconsAndRoutes":("native-editor-more-icons","native-add-personalization-icons"),
    "nativeCustomCoverSelectionCancelApplyPersist":("native-custom-cover-preview","native-custom-cover-home","native-custom-cover-detail"),
}
PERSONALIZATION_FRAMES_V5={**PERSONALIZATION_FRAMES_V4,
    "nativeEightRecentNotesAndActualHorizontalReturn":PERSONALIZATION_FRAMES_V4["nativeEightRecentNotesAndActualHorizontalReturn"]+("native-recent-all-expanded","native-recent-all-bottom"),
}

PERSONALIZATION_FRAMES_V6={**PERSONALIZATION_FRAMES_V5,
    "nativeEightRecentNotesAndActualHorizontalReturn":PERSONALIZATION_FRAMES_V5["nativeEightRecentNotesAndActualHorizontalReturn"]+("native-recent-default-expanded","native-recent-default-bottom"),
    "nativeBlankSaveAcknowledgesThenCommitsExactlyOneAndUnchangedSaveExits":PERSONALIZATION_FRAMES_V5["nativeBlankSaveAcknowledgesThenCommitsExactlyOneAndUnchangedSaveExits"]+("native-save-actual-confirmation",),
    "nativeChecklistSaveUsesSameWideHitTargetAndActualBlankValidation":PERSONALIZATION_FRAMES_V5["nativeChecklistSaveUsesSameWideHitTargetAndActualBlankValidation"]+("native-direct-personalization-checklist",),
    "nativeMoreAndInsertExposeRealPersonalizationIconsAndRoutes":PERSONALIZATION_FRAMES_V5["nativeMoreAndInsertExposeRealPersonalizationIconsAndRoutes"]+("native-direct-personalization-note",),
    "nativeHomeScanStartsExistingScannerAndCancelKeepsDraft":("native-home-scan-return",),
}

def frame_times(path):
    """Read only completed, unflagged frames reported by Android gfxinfo.

    Modern Android provides IntendedVsync and FrameCompleted timestamps in
    nanoseconds. Flagged/missing/malformed rows are counted but not interpreted.
    """
    lines=path.read_text().splitlines()
    times=[];excluded=0;header=None;inside=False;found=False
    for line in lines:
        if line.strip()=="---PROFILEDATA---":
            inside=not inside;header=None
            continue
        if not inside or not line.strip():continue
        cells=next(csv.reader([line]))
        if cells[0]=="Flags":
            header=cells
            if "IntendedVsync" in header and "FrameCompleted" in header:found=True
            else:header=None
            continue
        if header is None:continue
        row=dict(zip(header,cells))
        try:
            flag=int(row["Flags"]);start=int(row["IntendedVsync"]);end=int(row["FrameCompleted"])
            if flag or start<=0 or end<=start or end>=2**63-1:
                excluded+=1;continue
            times.append((end-start)/1e6)
        except (ValueError,KeyError):excluded+=1
    if not found:raise ValueError("No valid gfxinfo framestats profile header")
    if not times:raise ValueError("No eligible completed frame samples")
    return sorted(times),excluded

def quantile(ordered,q):
    return ordered[max(0,math.ceil(len(ordered)*q)-1)]

def frame_summary(path,budget):
    times,excluded=frame_times(path)
    return {"source":str(path),"eligible_frames":len(times),"excluded_rows":excluded,
            "duration_ms_p50":round(quantile(times,.50),3),"duration_ms_p95":round(quantile(times,.95),3),
            "duration_ms_p99":round(quantile(times,.99),3),"max_ms":round(times[-1],3),
            "budget_ms":budget,"over_budget":sum(x>budget for x in times)}

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def audit_receipts(root,commit=None):
    routes=json.loads((root/"entry-capture-receipt.json").read_text())
    editor=json.loads((root/"native-editor-audit-receipt.json").read_text())
    identity={k:routes.get(k) for k in ("commit","run","apk_sha256")}
    errors=[]
    version=editor.get("contract_version",1)
    if version>=4:
        variant=routes.get("build_variant")
        identity["build_variant"]=variant
        if variant not in ("debug","release") or editor.get("build_variant")!=variant:errors.append("Invalid or mismatched actual APK build variant")
        if variant=="release" and not (root/"release-binary-verification.txt").is_file():errors.append("Missing optimized native release signature/manifest proof")
    frame_contract=PERSONALIZATION_FRAMES_V6 if version>=6 else PERSONALIZATION_FRAMES_V5 if version>=5 else PERSONALIZATION_FRAMES_V4 if version>=4 else PERSONALIZATION_FRAMES
    for key,length in (("commit",40),("apk_sha256",64)):
        if not re.fullmatch(f"[0-9a-f]{{{length}}}",str(identity[key])):errors.append("Invalid "+key)
    if not identity["run"]:errors.append("Missing run ID")
    if commit and identity["commit"]!=commit:errors.append("Receipt differs from requested commit")
    if any(editor.get(k)!=v for k,v in identity.items()):errors.append("Route/editor receipts have different identity")
    def review(items,kind,names,expected):
        seen=set()
        failures=[]
        for row in items:
            theme,name=row.get("theme"),row.get(kind)
            if (theme,name) in seen:errors.append(f"Duplicate {kind}: {theme}/{name}")
            seen.add((theme,name))
            if theme not in THEMES or name not in expected:errors.append(f"Unexpected {kind}: {theme}/{name}");continue
            if row.get("test_passed") is not True:failures.append(f"{theme}/{name}")
            if kind=="route":
                if row.get("captured") is True:
                    for field,suffix in (("sha256",".png"),("hierarchy_sha256",".txt")):
                        path=root/theme/"entry"/(name+suffix)
                        if not path.is_file() or sha(path)!=row.get(field):
                            errors.append(f"Missing/mismatched capture {theme}/{name}{suffix}")
                elif row.get("test_passed") is True:errors.append(f"Passed route lacks capture: {theme}/{name}")
            if name=="nativeCaretHeightContractsExpandsAndRepeats" and row.get("test_passed") is True:
                if row.get("sampled_rendered_height_passed") is not True or not row.get("sample_count",0):
                    errors.append(f"Passed caret lacks actual measured frames: {theme}")
            if name=="nativeCategorizedPreviewsApplyActualSelectedText" and row.get("test_passed") is True:
                palette=row.get("palette_frame") or {}
                for filename,field in (("native-writer-palette.png","sha256"),("native-writer-palette.txt","hierarchy_sha256")):
                    path=root/theme/"editor-audit"/filename
                    if not path.is_file() or sha(path)!=palette.get(field):
                        errors.append(f"Missing/mismatched actual palette evidence {theme}/{filename}")
            if name in frame_contract and row.get("test_passed") is True:
                captures=row.get("personalization_frames") or {}
                if row.get("personalization_frames_complete") is not True:errors.append(f"Missing real personalization capture {theme}/{name}")
                for frame in frame_contract[name]:
                    identity=captures.get(frame) or {}
                    for field,suffix in (("sha256",".png"),("hierarchy_sha256",".txt")):
                        path=root/theme/"editor-audit"/(frame+suffix)
                        if not path.is_file() or sha(path)!=identity.get(field):errors.append(f"Missing/mismatched actual personalization frame {theme}/{frame}{suffix}")
            if name=="nativeLongDocumentTypingAndNavigationResponsiveness" and row.get("test_passed") is True:
                if row.get("actual_typing_passed") is not True or not row.get("actual_frame_latency_samples"):
                    errors.append(f"Passed typing audit lacks actual timings/frames: {theme}")
                for filename,field in (("native-typing-interaction-times.txt","typing_timings_sha256"),("native-typing-framestats.txt","frame_stats_sha256")):
                    path=root/theme/"editor-audit"/filename
                    if not path.is_file() or sha(path)!=row.get(field):
                        errors.append(f"Missing/mismatched actual typing evidence {theme}/{filename}")
        missing=set((t,n) for t in THEMES for n in names)-seen
        if missing:errors.append(f"Missing {kind} receipts: {sorted(missing)}")
        return {"total":len(items),"failed":sorted(failures),"passed":sum(x.get("test_passed") is True for x in items)}
    route_result=review(routes["routes"],"route",ROUTES,ROUTES)
    audit_names=AUDITS_V6 if version>=6 else AUDITS_V5 if version>=5 else AUDITS_V4 if version>=4 else AUDITS_V3 if version>=3 else AUDITS_V2 if version>=2 else AUDITS
    editor_result=review(editor["audits"],"test",audit_names,audit_names)
    anr=[]
    for path in sorted(root.glob("**/*lastanr.txt")):
        text=path.read_text(errors="replace")
        status="no ANR recorded" if "<no ANR has occurred since boot>" in text else "inspect dump"
        anr.append({"path":str(path.relative_to(root)),"status":status})
    return {"identity":identity,"routes":route_result,"editor_audits":editor_result,"last_anr_dumps":anr,
            "integrity_errors":errors,"performance_measurement":"not provided; route tests are not frame latency samples"}

def self_test():
    # Assert percentile and denominator behavior using synthetic unit fixtures
    # only; these are deliberately not represented as actual measurements.
    assert quantile([2.,8.,16.,24.,40.],.50)==16.
    assert quantile([2.,8.,16.,24.,40.],.95)==40.
    from tempfile import TemporaryDirectory
    with TemporaryDirectory() as d:
        p=Path(d)/"frames.txt"
        p.write_text("---PROFILEDATA---\nFlags,IntendedVsync,FrameCompleted\n0,1000000,9000000\n0,2000000,22000000\n1,1000000,999999999\n0,1000000,9223372036854775807\n---PROFILEDATA---\n")
        summary=frame_summary(p,16.667)
        assert summary["eligible_frames"]==2 and summary["excluded_rows"]==2 and summary["over_budget"]==1
        p.write_text("---PROFILEDATA---\nFlags,IntendedVsync,FrameCompleted\n0,1,0\n---PROFILEDATA---\n")
        try:frame_times(p)
        except ValueError:pass
        else:raise AssertionError("Accepted absent completed frames")
    print("Self-test: rejects missing eligible samples; excludes invalid/flagged rows.",file=sys.stderr)

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--evidence",type=Path,help="Extracted notes-android-evidence directory")
    p.add_argument("--commit",help="Exact expected source commit")
    p.add_argument("--framestats",type=Path,action="append",default=[],help="Actual captured adb shell dumpsys gfxinfo PACKAGE framestats text")
    p.add_argument("--budget-ms",type=float,help="Declared device/test frame budget; e.g. 16.667 for 60 Hz")
    p.add_argument("--self-test",action="store_true")
    args=p.parse_args()
    if args.self_test:self_test()
    if args.budget_ms is not None and (not math.isfinite(args.budget_ms) or args.budget_ms<=0):p.error("positive finite --budget-ms required")
    if args.framestats and args.budget_ms is None:p.error("--framestats requires explicit --budget-ms")
    if args.commit and not args.evidence:p.error("--commit requires --evidence")
    report=audit_receipts(args.evidence,args.commit) if args.evidence else {}
    if args.framestats:report["frame_latency_samples"]=[frame_summary(path,args.budget_ms) for path in args.framestats]
    if report:print(json.dumps(report,indent=2))
    if not (report or args.self_test):p.error("Specify existing evidence, existing framestats, or --self-test")
    # Fail on missing or failing native gates. Frame statistics are descriptive
    # until a measured acceptance threshold for the target device is agreed.
    return 1 if report.get("integrity_errors") or any(report.get(k,{}).get("failed") for k in ("routes","editor_audits")) else 0

if __name__=="__main__":
    try:sys.exit(main())
    except (ValueError,OSError,KeyError,TypeError) as error:
        print("FAIL:",error,file=sys.stderr);sys.exit(1)
