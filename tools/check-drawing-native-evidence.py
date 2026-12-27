#!/usr/bin/env python3
"""Fail closed on absent drawing tests/native PNG evidence; hash actual files.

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
args = parser.parse_args()
root = args.root
expected = {
    "android": {
        "canvas": ["native-blank-canvas", "native-layered-saved"],
        "tools": ["native-tools-library"],
        "export": ["native-png-export-confirmed"],
        "media": [],
        "pixels": [],
    },
    "ios": {
        "canvas": ["native-blank-canvas", "native-saved-layers", "native-reopened-layers"],
        "tools": ["native-tools-library"],
        "export": ["native-png-rendered-preview", "native-png-export"],
    },
}[args.platform]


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


rows = []
for theme in ("light", "dark"):
    for name, frames in expected.items():
        folder = root / theme / name
        status = folder / "status.txt"
        log = folder / "test.log"
        test_passed = status.is_file() and status.read_text().strip() == "0" and log.is_file()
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
                matches = [
                    folder / item["exportedFileName"] for item in attached
                    if item.get("suggestedHumanReadableName", "").startswith(label + "_")
                    and item.get("exportedFileName", "").endswith(".png")
                ]
                path = matches[0] if len(matches) == 1 else None
            else:
                path = folder / (label + ".png")
            receipt = png_receipt(path)
            if receipt is not None:
                captured[frame] = receipt
        rows.append({"theme": theme, "route": name, "test_passed": test_passed,
                     "log_sha256": hashlib.sha256(log.read_bytes()).hexdigest() if log.is_file() else None,
                     "frames": captured, "frames_complete": set(captured) == set(frames)})
overall = all(r["test_passed"] and r["frames_complete"] for r in rows)
root.mkdir(parents=True, exist_ok=True)
(root / "drawing-receipt.json").write_text(json.dumps({
    "platform": args.platform, "commit": os.environ.get("GITHUB_SHA"),
    "run": os.environ.get("GITHUB_RUN_ID"), "cases": rows, "passed": overall
}, indent=2) + "\n")
raise SystemExit(0 if overall else 1)
