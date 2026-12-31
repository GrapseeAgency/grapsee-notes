#!/usr/bin/env python3
"""Exact actual tracked platform source/tool/tree bytes, before/after build."""
import hashlib,json,subprocess,sys
from pathlib import Path
platform=sys.argv[1]
if platform not in ("android","iphone"):raise SystemExit(2)
folder="android" if platform=="android" else "ios"
workflow=".github/workflows/paper-"+platform+"-draft-desk-evidence.yml"
revision=subprocess.check_output(["git","rev-parse","HEAD"],text=True).strip()
subprocess.run(["git","diff","--quiet","HEAD","--",folder,"tools",workflow],check=True)
rows=subprocess.check_output(["git","ls-files","-s","-z","--",folder,"tools",workflow]).split(b"\0")
files={}
for row in rows:
    if not row:continue
    metadata,path=row.split(b"\t",1);mode,blob,stage=metadata.decode("ascii").split()
    name=path.decode("utf-8");f=Path(name)
    if mode not in ("100644","100755") or stage!="0" or f.is_symlink() or not f.is_file() or Path(name).is_absolute() or ".." in f.parts:
        raise ValueError("Unsafe actual source entry")
    size=f.stat().st_size
    git=hashlib.sha1(b"blob "+str(size).encode("ascii")+b"\0");sha=hashlib.sha256();length=0
    with f.open("rb") as stream:
        for block in iter(lambda:stream.read(1024*1024),b""):
            length+=len(block);git.update(block);sha.update(block)
    if length!=size or git.hexdigest()!=blob or name in files:raise ValueError("Actual tracked source changed")
    files[name]=dict(blob=blob,sha256=sha.hexdigest(),bytes=size,mode=mode)
if not files or workflow not in files:raise ValueError("Actual scoped source not inventoried")
print(json.dumps(dict(revision=revision,platform=platform,files=files),sort_keys=True))
