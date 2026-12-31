#!/usr/bin/env python3
"""Read-only independent observation of an explicitly disposable C fixture.

This is separate from the initial artwork observer: a real cover-file Cancel
must have an actual owned media checkpoint while the native picker is open.
No general private-file scan, Files-provider access, app writes or installation.
"""
from __future__ import annotations
import hashlib,json,re,sys,time
from pathlib import Path
from paper_draft_desk_observer import ios_container,read_iphone_path,process_iphone

CASES={"new-folder","photo-cancel"}
MAX_ENTRIES=24
MAX_TOTAL=128*1024*1024
class SnapshotRaced(Exception):pass

def retain(directory,key,data,known,all_known):
    if data is None:return None
    digest=hashlib.sha256(data).hexdigest()
    if digest not in known:
        if len(known)>=MAX_ENTRIES or sum(sum(a.values()) for a in all_known)+len(data)>MAX_TOTAL:
            raise ValueError("Scoped actual snapshot observation budget exceeded")
        path=directory/f"host-{key}-{digest}.json"
        with path.open("xb") as f:f.write(data)
        if path.read_bytes()!=data:raise ValueError("Actual scoped snapshot bytes changed")
        known[digest]=len(data)
    return digest

def capture(container,guest,directory,case,notebooks,media):
    base=container/"Library"/"Application Support"/"GrapseePaperBatchC"
    # A path can be atomically replaced/deleted between existence and open.
    # Skip that read only; never report a transient read error as absence.
    try:
        data=read_iphone_path(container,base/"notes-v1.json")
        draft=read_iphone_path(container,base/"editor-draft.json")
        handoff=read_iphone_path(container,base/"editor-handoff.json")
    except FileNotFoundError as error:
        raise SnapshotRaced() from error
    if draft is not None:raise ValueError("Unexpected explicit draft in supplemental scope")
    if case=="new-folder" and handoff is not None:raise ValueError("Unexpected media request in folder scope")
    pack=container/"Library"/"Application Support"/"paper-asset-packs"
    if pack.is_symlink() or pack.exists():raise ValueError("Unexpected pack store mutation")
    pid,rows=process_iphone(guest)
    n=retain(directory,"notebook",data,notebooks,(notebooks,media))
    m=retain(directory,"media",handoff,media,(notebooks,media))
    return dict(guest=guest,monotonicNs=time.monotonic_ns(),notebookSHA256=n,mediaSHA256=m,pid=pid,
                processRows=rows,explicitDraftAbsent=True,packStoreAbsent=True)

def main():
    guest,dirname,case=sys.argv[1:]
    if not re.fullmatch(r"[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}",guest) or case not in CASES:
        raise ValueError("Wrong exact isolated Simulator scope")
    directory=Path(dirname);notebooks={};media={};seen=False;last=None
    stop=directory/"observer-stop";deadline=time.monotonic()+2700
    with (directory/"host-observations.jsonl").open("x") as log:
        while time.monotonic()<deadline and not stop.exists():
            container=ios_container(guest)
            if container is None:
                if seen:raise ValueError("Actual observed private app container disappeared")
                time.sleep(.5);continue
            seen=True
            try:last=capture(container,guest,directory,case,notebooks,media)
            except SnapshotRaced:
                time.sleep(.1);continue
            log.write(json.dumps(last)+"\n");log.flush();time.sleep(.45)
        if not seen or not stop.is_file():raise ValueError("Actual scoped observer did not finish")
        container=ios_container(guest)
        if container is None:raise ValueError("Final actual scoped app container missing")
        # Final read must be unambiguous; do not waive a missing media cleanup.
        last=capture(container,guest,directory,case,notebooks,media)
        log.write(json.dumps(last)+"\n");log.flush()
    if last["notebookSHA256"] is None or last["mediaSHA256"] is not None:
        raise ValueError("Actual final notebook/media cleanup missing")
    if case=="photo-cancel" and not media:raise ValueError("No actual protected file handoff observed")
    if case=="new-folder" and media:raise ValueError("Unexpected actual handoff")
    manifest=dict(guest=guest,case=case,entries=notebooks,mediaEntries=media,
                  finalSHA256=last["notebookSHA256"],finalMediaSHA256=last["mediaSHA256"])
    with (directory/"host-observation-manifest.json").open("x") as f:json.dump(manifest,f,sort_keys=True)

if __name__=="__main__":main()
