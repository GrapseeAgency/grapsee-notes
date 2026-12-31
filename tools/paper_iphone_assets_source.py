#!/usr/bin/env python3
"""Exact actual iPhone artwork source and authorized test-only fixture bytes."""
import hashlib,json,subprocess,sys
from pathlib import Path
workflow=".github/workflows/paper-iphone-assets-evidence.yml"
fixture=json.loads(Path("tools/paper-batch-c-fixture-manifest.json").read_text())["files"]
fixtures=[row["path"] for row in fixture]
assert len(fixtures)==3 and all(row["testOnly"] for row in fixture)
paths=["ios","tools",workflow,*fixtures]
revision=subprocess.check_output(["git","rev-parse","HEAD"],text=True).strip()
subprocess.run(["git","diff","--quiet","HEAD","--",*paths],check=True)
rows=subprocess.check_output(["git","ls-files","-s","-z","--",*paths]).split(b"\0")
files={}
for row in rows:
    if not row:continue
    metadata,path=row.split(b"\t",1);mode,blob,stage=metadata.decode("ascii").split()
    name=path.decode("utf-8");f=Path(name)
    if mode not in ("100644","100755") or stage!="0" or f.is_symlink() or not f.is_file() or f.is_absolute() or ".." in f.parts:
        raise ValueError("Unsafe actual source entry")
    data=f.read_bytes();git=hashlib.sha1(b"blob "+str(len(data)).encode("ascii")+b"\0"+data).hexdigest()
    if git!=blob or name in files:raise ValueError("Actual tracked source changed")
    files[name]=dict(blob=blob,sha256=hashlib.sha256(data).hexdigest(),bytes=len(data),mode=mode)
for row in fixture:
    assert files[row["path"]]["bytes"]==row["bytes"] and files[row["path"]]["sha256"]==row["sha256"]
assert workflow in files
print(json.dumps(dict(revision=revision,platform="iphone-assets",files=files),sort_keys=True))
