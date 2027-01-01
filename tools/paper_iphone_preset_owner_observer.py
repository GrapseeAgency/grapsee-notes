#!/usr/bin/env python3
"""Read only the exact runner-owned synthetic Drawing fixture notebook.
No drawing/export provider access, no app writes, no process manipulation."""
from pathlib import Path
import hashlib,json,re,sys,time
from paper_draft_desk_observer import ios_container,read_iphone_path,process_iphone
from paper_android_active_journal_observer import write_once,write_json,SnapshotRaced
UUID=re.compile(r'[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}')

def stable(guest):
    root=ios_container(guest)
    if root is None:return None
    if root.is_symlink() or not UUID.fullmatch(root.name) or any(p.is_symlink() for p in (root.parent,root.parent.parent,root.parent.parent.parent)):
        raise ValueError('Unsafe exact synthetic simulator container')
    leaf=root/'Library'/'Application Support'/'GrapseePaperDrawingNative'/'notes-v1.json'
    first=process_iphone(guest)
    try:a=read_iphone_path(root,leaf);b=read_iphone_path(root,leaf)
    except (FileNotFoundError,ValueError) as e:
        if isinstance(e,FileNotFoundError) or str(e)=='Actual private leaf changed during read':raise SnapshotRaced(str(e)) from e
        raise
    last=process_iphone(guest)
    if a!=b or first!=last or ios_container(guest)!=root:raise SnapshotRaced('Actual same scoped sample changed')
    return a,dict(guest=guest,container=root.name,monotonicNs=time.monotonic_ns(),pid=last[0],processRows=last[1],notebookSHA256=hashlib.sha256(a).hexdigest() if a else None)

def main():
    mode,guest,directory=sys.argv[1:];d=Path(directory)
    if mode not in ('initial','observe') or not UUID.fullmatch(guest) or not d.is_dir() or d.is_symlink():raise ValueError('Wrong disposable simulator scope')
    if mode=='initial':
        if ios_container(guest) is not None or process_iphone(guest)[0] is not None:raise ValueError('Actual synthetic preinstall scope not empty')
        write_json(d,'host-initial.json',dict(guest=guest,containerAbsent=True,processAbsent=True,monotonicNs=time.monotonic_ns()));return
    stop=d/'observer-stop';deadline=time.monotonic()+2400;known={};last=None;seen=False
    with (d/'host-observations.jsonl').open('x') as output:
        while time.monotonic()<deadline and not stop.exists():
            try:value=stable(guest)
            except SnapshotRaced:time.sleep(.2);continue
            if value is None:
                if seen:raise ValueError('Actual observed private container disappeared')
                time.sleep(.3);continue
            seen=True;data,row=value;digest=row['notebookSHA256']
            if digest and digest not in known:
                if len(known)>=20 or sum(known.values())+len(data)>64*1024*1024:raise ValueError('Synthetic observation budget exceeded')
                write_once(d,'host-notebook-'+digest+'.json',data);known[digest]=len(data)
            output.write(json.dumps(row,sort_keys=True)+'\n');output.flush();last=row;time.sleep(.35)
        if not seen or not stop.is_file():raise ValueError('Actual scoped observer did not complete')
        value=stable(guest)
        if value is None or value[0] is None:raise ValueError('Final actual synthetic notebook absent')
        data,last=value;digest=last['notebookSHA256']
        if digest not in known:
            if len(known)>=20 or sum(known.values())+len(data)>64*1024*1024:raise ValueError('Synthetic final observation budget exceeded')
            write_once(d,'host-notebook-'+digest+'.json',data);known[digest]=len(data)
        output.write(json.dumps(last,sort_keys=True)+'\n');output.flush()
    write_json(d,'host-final.json',last);write_json(d,'host-observation-manifest.json',known)
if __name__=='__main__':main()
