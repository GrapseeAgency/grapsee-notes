#!/usr/bin/env python3
"""Fail closed on absent drawing tests, verified native frames and actual hierarchies.

Used only by the explicit drawing-evidence opt-in. No APK or production data.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import struct

parser = argparse.ArgumentParser()
parser.add_argument("platform", choices=["android", "ios"])
parser.add_argument("root", type=Path)
parser.add_argument("--logical", action="store_true", help="require every supplemental actual logical journey")
args = parser.parse_args()
root = args.root
expected = {
    "android": {
        "canvas": ["native-blank-canvas", "native-inked-canvas", "native-undone-canvas",
                   "native-redone-canvas", "native-layered-saved", "native-reopened-layers"],
        "tools": ["native-tools-library", "native-bucket-filled"],
        "export": ["native-png-export-confirmed"],
        "media": [],
        "pixels": [],
    },
    "ios": {
        "canvas": ["native-blank-canvas", "native-inked-canvas", "native-undone-canvas",
                   "native-redone-canvas", "native-saved-layers", "native-reopened-layers"],
        "tools": ["native-tools-library", "native-bucket-filled"],
        "export": ["native-png-rendered-preview", "native-png-export"],
    },
}[args.platform]

android_logic = ['logic-allPencilAndInkVariantsActuallyDraw', 'logic-allPaintAndTextureVariantsActuallyDraw', 'logic-everyShapeVectorDiagramAndMaterialMarkActuallyDraws', 'logic-everyEraserAndBlendChangesRealLayerPixelsWithoutPaintingBrushColour', 'logic-paletteHarmonyRealColourPickAndGradientProduceMeaningfulResult', 'logic-realSelectionModesRefineAndLayerMasksHaveObservableResults', 'logic-actualVectorAnchorsAndEveryTransformChangeEditableImage', 'logic-allGuideKindsAndPaperSettingsAffectActualCanvas', 'logic-everyTextStyleAndDiagramNoteActuallyRenderEditableText', 'logic-layersDuplicateDeleteGroupVisibilityLockAndOpacityUseActualObjects', 'logic-allImageEffectsIncludingOfflineAutoToneChangeActualLayerAndReset', 'logic-stylusPreferencesAndActualTwoFingerUndoDoNotCreateStrayArtwork', 'logic-realFrameTimelineOnionSkinDuplicateAndPlayback', 'logic-brushAndWorkspacePresetsRestoreActualSavedConfiguration', 'logic-magicWandSelectedPixelsLiftMoveScaleAndUndoWithoutFlattening', 'logic-file-nativePngDpiEditableSvgLayeredPsdAndProjectActualFileRoundTrips', 'logic-file-nativeGifActualMultipleFramesAndShareChooserWithoutSending', 'logic-file-nativeLearnedDenoiseReducesMeasuredNoiseInActualImportedAndExportedImage']
ios_logic = ['testNativeEachPencilAndInkingVariantDrawsAndUndoes', 'testNativeEachPaintAndMaterialBrushVariantDrawsAndUndoes', 'testNativeEveryShapePathDiagramAndStampProducesRealPixels', 'testNativeEraseAndFourPixelBlendModesProduceUndoableOutput', 'testNativeMagicWandLiftMoveScaleAndUndoRestoresOriginalPixels', 'testNativeAllTextStylesAndDiagramNoteRenderAndUndo', 'testNativeLayerToneFiltersAndResetActualOutput', 'testNativeGradientSavedSwatchWorkspaceAndFingerPreference', 'testNativeLayeredPsdAndGifProjectSvgActualFileReceiptsAndPsdReopen']
if args.logical:
    if args.platform == "android":
        expected.update({case: [] for case in android_logic})
    else:
        expected["logical"] = []


def png_receipt(path):
    if path is None or not path.is_file():
        return None
    data = path.read_bytes()
    if len(data) < 24 or data[:8] != b"\x89PNG\r\n\x1a\n" or data[12:16] != b"IHDR":
        return None
    w, h = struct.unpack(">II", data[16:24])
    if w < 100 or h < 100:
        return None
    return {"path": str(path.relative_to(root)), "width": w, "height": h,
            "sha256": hashlib.sha256(data).hexdigest()}


def hierarchy_receipt(path, platform, route, frame):
    if path is None or not path.is_file():
        return None
    data = path.read_bytes()
    try:
        content = data.decode("utf-8")
        lower = content.lower()
    except UnicodeDecodeError:
        return None
    if not data or "diagnostic_only=true" in lower:
        return None
    lines = set(content.splitlines())
    if not {"route=" + route, "capture=" + frame, "stable_frames=2"} <= lines:
        return None
    if platform == "android":
        # The test samples two actual identical foreground frames with the same
        # native visible hierarchy before saving both files. The prior run
        # captured Home under a drawing filename; PNG magic alone is not proof.
        if "rootPackage=com.grapsee.notes" not in lines:
            return None
        if any(s in lower for s in ("quick access", "recent notes", "no notes yet")):
            return None
        required = (("complete tools library", "tool categories", "pens & pencils")
                    if route == "tools" else ("drawing canvas", "save drawing"))
        if route == "export":
            required += ("exported png successfully",)
    else:
        # XCTest stores a real app.debugDescription alongside the verified
        # screenshot, not fabricated expected text. Named accessibility IDs
        # prove the presented native studio/preview is represented.
        if "home-draw" in lower:
            return None
        required = (("drawing-library", "drawing-category-pencils")
                    if route == "tools" else ("drawing-canvas",))
        if frame == "native-png-rendered-preview":
            required = ("drawing-export-receipt", "drawing-export-preview")
        elif route == "export":
            required += ("drawing-feedback", "drawing exported")
    if any(token not in lower for token in required):
        return None
    return {"path": str(path.relative_to(root)), "sha256": hashlib.sha256(data).hexdigest()}


rows = []
for theme in ("light", "dark"):
    for name, frames in expected.items():
        folder = root / theme / name
        status = folder / "status.txt"
        log = folder / "test.log"
        test_passed = status.is_file() and status.read_text().strip() == "0" and log.is_file()
        if test_passed and name in android_logic and args.platform == "android":
            native_log = log.read_text(errors="replace")
            test_passed = ("OK (1 test)" in native_log and "AssumptionViolated" not in native_log
                           and "FAILURES!!!" not in native_log)
        if test_passed and name == "logical" and args.platform == "ios":
            import re
            native_log = log.read_text(errors="replace")
            test_passed = all(re.search(r"Test Case[^\n]*" + re.escape(method) + r"[^\n]*passed", native_log)
                              for method in ios_logic)
        attached = []
        manifest = folder / "manifest.json"
        if args.platform == "ios" and manifest.is_file():
            try:
                attached = [a for group in json.loads(manifest.read_text()) for a in group.get("attachments", [])]
            except (TypeError, ValueError):
                test_passed = False
        captured = {}
        for frame in frames:
            label = "drawing-" + frame
            if args.platform == "ios":
                def attachment(name, extension):
                    matches = [
                        folder / item["exportedFileName"] for item in attached
                        if item.get("suggestedHumanReadableName", "").startswith(name + "_")
                        and item.get("exportedFileName", "").endswith(extension)
                    ]
                    return matches[0] if len(matches) == 1 else None
                path = attachment(label, ".png")
                hierarchy_path = attachment(label + "-hierarchy", ".txt")
            else:
                path = folder / (label + ".png")
                hierarchy_path = folder / (label + ".txt")
            receipt = png_receipt(path)
            # The Tools journey deliberately returns to the real canvas to
            # verify a connected-region bucket fill, not a library overlay.
            frame_route = "canvas" if frame == "native-bucket-filled" else name
            h = hierarchy_receipt(hierarchy_path, args.platform, frame_route, frame)
            if receipt is not None and h is not None:
                captured[frame] = {**receipt, "hierarchy": h}
        rows.append({"theme": theme, "route": name, "test_passed": test_passed,
                     "log_sha256": hashlib.sha256(log.read_bytes()).hexdigest() if log.is_file() else None,
                     "verified_native_frames": captured, "frames_complete": set(captured) == set(frames)})
overall = all(r["test_passed"] and r["frames_complete"] for r in rows)
root.mkdir(parents=True, exist_ok=True)
(root / "drawing-receipt.json").write_text(json.dumps({
    "platform": args.platform, "commit": os.environ.get("GITHUB_SHA"),
    "run": os.environ.get("GITHUB_RUN_ID"), "logical_opt_in": args.logical, "cases": rows, "passed": overall
}, indent=2) + "\n")
raise SystemExit(0 if overall else 1)
