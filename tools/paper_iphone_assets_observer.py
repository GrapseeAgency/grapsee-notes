#!/usr/bin/env python3
"""Read only the synthetic C fixture notebook and exact Product Roadmap exports
on the explicitly created disposable iPhone. No app writes, no Files access,
no general private directory scanning or external recipient."""
from __future__ import annotations
import hashlib,json,os,re,stat,sys,time,uuid
from pathlib import Path
from paper_draft_desk_observer import ios_container,read_iphone_path,process_iphone

EXPORTS={f"Product Roadmap.{ext}":f"actual-sticker-export.{ext}" for ext in ("pdf","png","txt","md")}
MAX_SNAPSHOTS=24
MAX_TOTAL=128*1024*1024
def sha(data):return hashlib.sha256(data).hexdigest()

def leaf(path,maximum):
    if path.is_symlink() or not path.is_file():raise ValueError("Unsafe actual synthetic export")
    fd=os.open(path,os.O_RDONLY|os.O_NOFOLLOW)
    try:
        info=os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or not 0<info.st_size<=maximum:raise ValueError("Actual export outside bound")
        with os.fdopen(fd,"rb",closefd=False) as stream:data=stream.read(maximum+1)
        if len(data)!=info.st_size:raise ValueError("Actual export changed during read")
        return data
    finally:os.close(fd)

def collect_exports(container,directory,captured):
    tmp=container/"tmp"
    if tmp.is_symlink() or not tmp.is_dir():raise ValueError("Actual synthetic temporary directory missing")
    for name,out in EXPORTS.items():
        if name in captured:continue
        matches=[]
        for parent in tmp.iterdir():
            if parent.is_symlink() or not parent.is_dir():continue
            try:uuid.UUID(parent.name)
            except ValueError:continue
            candidate=parent/name
            if candidate.exists() or candidate.is_symlink():
                if candidate.is_symlink() or not candidate.is_file():raise ValueError("Unsafe exact synthetic export leaf")
                matches.append(candidate)
        if len(matches)>1:raise ValueError("Ambiguous actual synthetic export")
        if not matches:continue
        try:
            a=leaf(matches[0],32*1024*1024);time.sleep(.05);b=leaf(matches[0],32*1024*1024)
        except FileNotFoundError:continue
        if a!=b:continue
        path=directory/out
        with path.open("xb") as target:target.write(a)
        assert path.read_bytes()==a
        captured[name]=dict(name=out,sha256=sha(a),bytes=len(a))

def capture(container,guest,directory,known,case,captured):
    base=container/"Library"/"Application Support"/"GrapseePaperBatchC"
    data=read_iphone_path(container,base/"notes-v1.json")
    # No explicit draft or media handoff is requested by these two tests.
    for name in ("editor-draft.json","editor-handoff.json"):
        if read_iphone_path(container,base/name) is not None:raise ValueError("Unexpected private C editor checkpoint")
    pack=container/"Library"/"Application Support"/"paper-asset-packs"
    if pack.is_symlink() or pack.exists():raise ValueError("Canceled Files picker unexpectedly wrote a pack store")
    pid,rows=process_iphone(guest)
    digest=None
    if data is not None:
        digest=sha(data)
        if digest not in known:
            if len(known)>=MAX_SNAPSHOTS or sum(known.values())+len(data)>MAX_TOTAL:raise ValueError("Synthetic notebook observation budget exceeded")
            with (directory/f"host-notebook-{digest}.json").open("xb") as f:f.write(data)
            known[digest]=len(data)
    if case=="sticker":collect_exports(container,directory,captured)
    return dict(guest=guest,monotonicNs=time.monotonic_ns(),notebookSHA256=digest,pid=pid,processRows=rows,
                explicitDraftAbsent=True,mediaAbsent=True,packStoreAbsent=True)

def main():
    guest,dirname,case=sys.argv[1:]
    if not re.fullmatch(r"[0-9A-Fa-f-]{36}",guest) or case not in ("sticker","cover-folder"):raise ValueError("Wrong fresh scope")
    directory=Path(dirname);known={};captured={};seen=False;last=None
    deadline=time.monotonic()+2700
    stop=directory/"observer-stop"
    with (directory/"host-observations.jsonl").open("x") as log:
        while time.monotonic()<deadline and not stop.exists():
            container=ios_container(guest)
            if container is None:
                if seen:raise ValueError("Actual private app container disappeared")
                time.sleep(.5);continue
            seen=True
            last=capture(container,guest,directory,known,case,captured)
            log.write(json.dumps(last)+"\n");log.flush();time.sleep(.45)
        if not seen or not stop.is_file():raise ValueError("Actual scoped observer did not finish")
        container=ios_container(guest)
        if container is None:raise ValueError("Actual final private app container unavailable")
        last=capture(container,guest,directory,known,case,captured)
        log.write(json.dumps(last)+"\n");log.flush()
    if not last or last["notebookSHA256"] is None:raise ValueError("Actual final notebook absent")
    manifest=dict(guest=guest,entries=known,finalSHA256=last["notebookSHA256"],exports=captured)
    with (directory/"host-observation-manifest.json").open("x") as f:json.dump(manifest,f,sort_keys=True)
    if case=="sticker" and set(captured)!=set(EXPORTS):raise ValueError("Missing actual native share-export bytes")
    if case=="cover-folder" and captured:raise ValueError("Unexpected export")
if __name__=="__main__":main()
