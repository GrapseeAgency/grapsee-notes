#!/usr/bin/env python3
"""Prepare the complete, pinned, install-time artwork distribution from the
owner's private staged source. No downloads, credentials, ZIP extraction, or
public uploads. A base source build without this flag is deliberately not
called the complete artwork distribution.
"""
import argparse
import hashlib
import json
import os
import shutil
import struct
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PLAN = ROOT / "app/src/main/assets/paper_asset_catalog/integrated-default-artwork-manifest-v1.json"
PLAN_SHA = "942813f45e77a7038e222426464179927782588cee59ab22367af9bafdfc30e5"
MAGIC = {"compatibility": b"GRAPSEE-PAPER-PACK\n", "original cover": b"GRAPSEE-PAPER-HQ\n", "stationery": b"GRAPSEE-PAPER-STYLES\n"}

def digest_file(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

def verify(path, row):
    if not path.is_file() or path.is_symlink() or path.stat().st_size != row["bytes"]:
        raise ValueError("missing or incorrect size")
    with path.open("rb") as f:
        magic = MAGIC[row["kind"]]
        if f.read(len(magic)) != magic:
            raise ValueError("wire type")
        n = struct.unpack(">I", f.read(4))[0]
        if not 0 < n <= 2 * 1024 * 1024:
            raise ValueError("header bound")
        raw = f.read(n)
        if len(raw) != n or hashlib.sha256(raw).hexdigest() != row["manifestSHA256"]:
            raise ValueError("header SHA")
        manifest = json.loads(raw)
        if len(manifest["entries"]) != row["entries"]:
            raise ValueError("entry count")
    if digest_file(path) != row["wireSHA256"]:
        raise ValueError("wire SHA")

def module_assets(group):
    return ROOT / group / "src/main/assets"

def main():
    ap = argparse.ArgumentParser()
    mode = ap.add_mutually_exclusive_group(required=True)
    mode.add_argument("--verify-stage", action="store_true")
    mode.add_argument("--audit-source", type=Path)
    mode.add_argument("--prepare-stage", type=Path)
    args = ap.parse_args()
    raw = PLAN.read_bytes()
    if hashlib.sha256(raw).hexdigest() != PLAN_SHA:
        raise SystemExit("Unrecognized delivery plan")
    plan = json.loads(raw)
    groups = plan["assetGroups"]
    source = args.audit_source or args.prepare_stage
    if source:
        source = source.resolve(strict=True)
    failures = []
    checked = []
    for group in groups:
        g = group["id"]
        folder = (source / g) if source else (module_assets(g) / g)
        if folder.is_symlink():
            failures.append(f"{g}: linked directory")
            continue
        for row in group["files"]:
            path = folder / row["filename"]
            try:
                verify(path, row)
                checked.append((g, row, path))
            except (OSError, ValueError, KeyError, struct.error) as e:
                failures.append(f"{g}/{row['filename']}: {e}")
        if not source and folder.is_dir():
            if {p.name for p in folder.iterdir()} != {r["filename"] for r in group["files"]}:
                failures.append(f"{g}: unexpected extra or absent asset")
    if failures or len(checked) != plan["assetWireCount"]:
        print(f"INCOMPLETE artwork distribution: {len(checked)}/{plan['assetWireCount']} exact wires.", file=sys.stderr)
        for f in failures:
            print(f, file=sys.stderr)
        return 1
    if args.prepare_stage:
        # Refuse to overwrite an existing staging directory; the user-owned
        # source and previously prepared output remain untouched.
        if any(module_assets(g["id"]).exists() for g in groups):
            raise SystemExit("Staging directories already exist; inspect and use --verify-stage")
        temporary = []
        try:
            for group in groups:
                g = group["id"]
                assets = module_assets(g)
                assets.parent.mkdir(parents=True, exist_ok=True)
                temp = Path(tempfile.mkdtemp(prefix=".paper-art-stage-", dir=assets.parent))
                temporary.append((temp, assets))
                group_dir = temp / g
                group_dir.mkdir()
                for gg, row, path in checked:
                    if gg != g:
                        continue
                    destination = group_dir / row["filename"]
                    # Same local storage may share unchanged bytes; elsewhere
                    # copy. Every final build rechecks all immutable digests.
                    try:
                        os.link(path, destination)
                    except OSError:
                        shutil.copyfile(path, destination)
                    verify(destination, row)
            for temp, assets in temporary:
                if assets.exists():
                    raise RuntimeError("Staging destination appeared")
                temp.rename(assets)
        finally:
            for temp, _ in temporary:
                if temp.exists():
                    shutil.rmtree(temp)
    print(f"Exact complete source: {len(checked)} wires, {sum(r['bytes'] for _,r,_ in checked):,} bytes, {plan['uniqueAssetIDs']:,} artwork IDs.")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
