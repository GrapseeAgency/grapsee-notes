#!/usr/bin/env python3
"""Hash real built simulator launcher plus actual linked debug dylib and test
bundle. No flags are changed to force a build representation."""
import hashlib,json,re,sys
from pathlib import Path
root=Path(sys.argv[1])/"Build/Products/Debug-iphonesimulator"
log=Path(sys.argv[2]).read_text(encoding="utf-8",errors="strict")
app=root/"GrapseeNotes.app"
test_roots=list(root.glob("*UITests-Runner.app/PlugIns/GrapseeNotesUITests.xctest"))
if len(test_roots)!=1:raise SystemExit("Actual unique XCTest bundle unavailable")
files=[app/"GrapseeNotes",test_roots[0]/"GrapseeNotesUITests"]
dylib=app/"GrapseeNotes.debug.dylib"
if dylib.exists() or re.search(r"(?m)^\s*Ld .*GrapseeNotes[.]app/GrapseeNotes[.]debug[.]dylib ",log):files.append(dylib)
for path in files:
    if not path.is_file() or path.is_symlink() or path.stat().st_size<=0:raise SystemExit("Actual code missing")
out={str(p.relative_to(root)):dict(bytes=p.stat().st_size,sha256=hashlib.sha256(p.read_bytes()).hexdigest()) for p in files}
print(json.dumps(out,sort_keys=True))
