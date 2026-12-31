#!/usr/bin/env python3
"""Compare the actual built app's copied portable artwork resources to exact
tracked source files. Read-only; no resource or executable injection."""
from pathlib import Path
import hashlib,json,sys
app=Path(sys.argv[1])/"Build/Products/Debug-iphonesimulator/GrapseeNotes.app"/"PaperAssets"
source=Path("ios/App/PaperAssets")
def index(root):
    if not root.is_dir() or root.is_symlink():raise ValueError("Actual asset directory missing")
    rows={}
    for f in sorted(root.rglob("*")):
        if f.is_symlink() or (not f.is_file() and not f.is_dir()):raise ValueError("Unsafe actual resource")
        if f.is_file():
            raw=f.read_bytes();rows[f.relative_to(root).as_posix()]={"bytes":len(raw),"sha256":hashlib.sha256(raw).hexdigest()}
    return rows
actual=index(app);expected=index(source)
if actual!=expected:raise ValueError("Actual built app resource bytes differ from tracked source")
manifest=json.loads((source/"starter/manifest.json").read_text())
if len(manifest["entries"])!=82 or len(actual)!=84:raise ValueError("Actual expected starter/descriptor resource count differs")
print(json.dumps(actual,sort_keys=True))
