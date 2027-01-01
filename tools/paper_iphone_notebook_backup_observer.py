#!/usr/bin/env python3
"""Read only the exact disposable D-fixture original notebook. Never read or
scan Files provider storage, other synthetic sidecars, or modify app data."""
from pathlib import Path
import hashlib,json,re,sys,time
from paper_draft_desk_observer import ios_container,read_iphone,process_iphone
from paper_android_active_journal_observer import write_once,write_json,SnapshotRaced
UUID=re.compile(r'[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}')

def stable(guest):
    root=ios_container(guest)
    if root is None:return None
    if root.is_symlink() or not UUID.fullmatch(root.name) or any(p.is_symlink() for p in (root.parent,root.parent.parent,root.parent.parent.parent)):raise ValueError('Unsafe exact disposable app container')
    first=process_iphone(guest)
    try:a=read_iphone(root,'notes-v1.json');b=read_iphone(root,'notes-v1.json')
    except (FileNotFoundError,ValueError) as e:
        if isinstance(e,FileNotFoundError) or str(e)=='Actual private leaf changed during read':raise SnapshotRaced(str(e)) from e
        raise
    last=process_iphone(guest)
    if a!=b or first!=last or ios_container(guest)!=root:raise SnapshotRaced('Actual current synthetic observation changed')
    return a,dict(guest=guest,container=root.name,monotonicNs=time.monotonic_ns(),pid=last[0],processRows=last[1],notebookSHA256=hashlib.sha256(a).hexdigest() if a else None)

def main():
    mode,guest,directory=sys.argv[1:];d=Path(directory)
    if mode not in ('initial','observe') or not UUID.fullmatch(guest) or not d.is_dir() or d.is_symlink():raise ValueError('Wrong actual disposable iPhone scope')
    if mode=='initial':
        if ios_container(guest) is not None or process_iphone(guest)[0] is not None:raise ValueError('Actual fresh synthetic guest not empty')
        write_json(d,'host-initial.json',dict(guest=guest,containerAbsent=True,processAbsent=True,monotonicNs=time.monotonic_ns()));return
    stop=d/'observer-stop';deadline=time.monotonic()+1500;original=None;seen=False
    with (d/'host-observations.jsonl').open('x') as out:
        while time.monotonic()<deadline and not stop.exists():
            try:value=stable(guest)
            except SnapshotRaced:time.sleep(.15);continue
            if value is None:
                if seen:raise ValueError('Actual private container disappeared')
                time.sleep(.3);continue
            seen=True;data,row=value
            if data is not None and original is None:original=data;write_once(d,'host-original-notebook.json',data)
            if original is not None and data!=original:
                if data is not None:write_once(d,'host-unexpected-changed-notebook.json',data)
                raise ValueError('Actual original synthetic notebook changed while exporting')
            out.write(json.dumps(row,sort_keys=True)+'\n');out.flush();time.sleep(.3)
        if not seen or original is None or not stop.is_file():raise ValueError('Actual initial synthetic notebook or scoped observer missing')
        value=stable(guest)
        if value is None or value[0]!=original:
            if value and value[0] is not None:write_once(d,'host-unexpected-changed-final-notebook.json',value[0])
            raise ValueError('Actual final synthetic original notebook differs')
        data,row=value;out.write(json.dumps(row,sort_keys=True)+'\n');out.flush()
    write_once(d,'host-final-notebook.json',data);write_json(d,'host-final.json',row)
if __name__=='__main__':main()
