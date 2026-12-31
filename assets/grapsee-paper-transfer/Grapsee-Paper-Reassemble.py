#!/usr/bin/env python3
"""Reassemble original Grapsee Paper master archive from 21 numbered parts."""
from pathlib import Path
import hashlib, shutil, zipfile, sys

root = Path(__file__).resolve().parent
parts = [root / f"Grapsee-Paper.part-{i:02d}" for i in range(21)]
missing = [p.name for p in parts if not p.is_file()]
if missing:
    sys.exit("Missing parts: " + ", ".join(missing))
out = root / "Grapsee-Paper-Master-Asset-Pack.zip"
with out.open("wb") as dest:
    for part in parts:
        with part.open("rb") as src:
            shutil.copyfileobj(src, dest)
expected = (root / "Grapsee-Paper-SHA256.txt").read_text(encoding="utf-8").split()[0]
with out.open("rb") as f:
    actual = hashlib.file_digest(f, "sha256").hexdigest()
if actual != expected:
    out.unlink(missing_ok=True)
    sys.exit("SHA-256 mismatch: archive deleted; re-download the affected parts.")
with zipfile.ZipFile(out) as z:
    bad = z.testzip()
    if bad is not None:
        sys.exit("ZIP integrity check failed on " + bad)
print("SHA-256 and ZIP verified:", out)
