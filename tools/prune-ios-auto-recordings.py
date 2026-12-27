#!/usr/bin/env python3
"""Keep named native evidence and failure screenshots in transferable ZIPs.

Xcode's exporter adds timestamped automatic "Screen Recording ...mp4"
attachments on failed XCTest routes. Those unrelated full recordings made
the observed 5832e1c archive 1.099 GB and its retrieval failed. Remove only
that exact auto-generated video naming pattern, retaining the original
manifest, every PNG/text/timing/motion attachment, any deliberately named
video, and a hash/size receipt for each omitted automatic recording.
"""
import argparse
import hashlib
import json
import re
import tempfile
from pathlib import Path

AUTO_VIDEO = re.compile(r"^Screen Recording \d{4}-\d{2}-\d{2} at .+\.(?:mp4|mov)$", re.IGNORECASE)
RECEIPT = "omitted-automatic-screen-recordings.json"
POLICY = "Only timestamp-named automatic Xcode Screen Recording video; every named evidence, screenshot, timing and motion attachment kept."


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def save_receipt(path, rows):
    temp = path.with_suffix(".tmp")
    temp.write_text(json.dumps({"policy": POLICY, "recordings": rows}, indent=2) + "\n")
    temp.replace(path)


def prune(root):
    count = 0
    for manifest in sorted(root.rglob("manifest.json")):
        try:
            groups = json.loads(manifest.read_text())
        except (OSError, ValueError):
            # Unknown/malformed manifests never authorize removing files.
            continue
        if not isinstance(groups, list):
            continue
        receipt = manifest.parent / RECEIPT
        prior = []
        if receipt.is_file():
            prior = json.loads(receipt.read_text()).get("recordings", [])
        rows = {row["exported_file_name"]: row for row in prior}
        for group in groups:
            if not isinstance(group, dict):
                continue
            for attachment in group.get("attachments", []):
                if not isinstance(attachment, dict):
                    continue
                exported = attachment.get("exportedFileName", "")
                name = attachment.get("suggestedHumanReadableName", "")
                if not isinstance(exported, str) or not isinstance(name, str):
                    continue
                if not AUTO_VIDEO.fullmatch(name) or Path(exported).suffix.lower() not in (".mp4", ".mov"):
                    continue
                # The manifest can identify only an actual ordinary child of
                # its own export directory. Never follow paths or symlinks.
                if not exported or Path(exported).name != exported:
                    continue
                path = manifest.parent / exported
                if path.is_symlink():
                    continue
                if not path.is_file():
                    if exported in rows:
                        rows[exported]["removed"] = True
                    continue
                row = {
                    "exported_file_name": exported,
                    "suggested_name": name,
                    "size_bytes": path.stat().st_size,
                    "sha256": digest(path),
                    "removed": False,
                }
                rows[exported] = row
                # Preserve provenance before any omission; a partial run
                # cannot silently lose the identity of a removed recording.
                save_receipt(receipt, list(rows.values()))
                path.unlink()
                row["removed"] = not path.exists()
                count += int(row["removed"])
                save_receipt(receipt, list(rows.values()))
        if rows:
            save_receipt(receipt, list(rows.values()))
    return count


def self_test():
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        folder = root / "route"
        folder.mkdir()
        files = {
            "auto.mp4": ("Screen Recording 2026-12-26 at 06.18.47 PM.mp4", b"auto video"),
            "failure.png": ("Failure screenshot", b"failure image"),
            "sample.png": ("notes-caret-motion-frame-00.png", b"named motion"),
            "timing.txt": ("notes-native-typing-interaction-times.txt", b"native timings"),
            "named.mp4": ("notes-user-requested-motion.mp4", b"named video"),
            "other.mp4": ("Unknown video", b"unknown video"),
        }
        for file, (_, data) in files.items():
            (folder / file).write_bytes(data)
        (root / "outside.mp4").write_bytes(b"not in export")
        attachments = [{"exportedFileName": f, "suggestedHumanReadableName": n} for f, (n, _) in files.items()]
        attachments.append({"exportedFileName": "../outside.mp4", "suggestedHumanReadableName": "Screen Recording 2026-12-26 at 06.18.47 PM.mp4"})
        (folder / "manifest.json").write_text(json.dumps([{"attachments": attachments}]))
        assert prune(root) == 1
        assert not (folder / "auto.mp4").exists()
        for file, (_, data) in files.items():
            if file != "auto.mp4":
                assert (folder / file).read_bytes() == data
        assert (root / "outside.mp4").read_bytes() == b"not in export"
        rows = json.loads((folder / RECEIPT).read_text())["recordings"]
        assert len(rows) == 1 and rows[0]["removed"] and rows[0]["sha256"] == hashlib.sha256(b"auto video").hexdigest()
        assert prune(root) == 0
        assert (folder / "manifest.json").is_file()
    print("Self-test passed: only automatic video omitted; failure PNG, named PNG/text/video, manifest and other files preserved.")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("folder", type=Path, nargs="?")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        self_test()
    elif args.folder:
        print(f"Omitted {prune(args.folder)} identified unrelated automatic Xcode video(s); named native evidence kept.")
    else:
        parser.error("provide a folder or --self-test")


if __name__ == "__main__":
    main()
