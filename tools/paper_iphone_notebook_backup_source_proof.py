#!/usr/bin/env python3
"""Exact actual tracked iPhone/tool source bytes before and after native build."""
import hashlib,json,subprocess
from pathlib import Path
workflow='.github/workflows/paper-iphone-notebook-backup-evidence.yml'
revision=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip()
subprocess.run(['git','diff','--quiet','HEAD','--','ios','tools',workflow],check=True)
files={}
for row in subprocess.check_output(['git','ls-files','-s','-z','--','ios','tools',workflow]).split(b'\0'):
    if not row:continue
    meta,path=row.split(b'\t',1);mode,blob,stage=meta.decode('ascii').split();name=path.decode();p=Path(name)
    if mode not in ('100644','100755') or stage!='0' or p.is_absolute() or '..' in p.parts or p.is_symlink() or not p.is_file():raise ValueError('Unsafe tracked source')
    data=p.read_bytes()
    if hashlib.sha1(b'blob '+str(len(data)).encode()+b'\0'+data).hexdigest()!=blob or name in files:raise ValueError('Tracked source changed')
    files[name]=dict(blob=blob,sha256=hashlib.sha256(data).hexdigest(),bytes=len(data),mode=mode)
if workflow not in files:raise ValueError('Scoped actual workflow missing')
print(json.dumps(dict(revision=revision,files=files),sort_keys=True))
