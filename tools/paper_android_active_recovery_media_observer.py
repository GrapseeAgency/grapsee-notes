#!/usr/bin/env python3
"""Read only exact synthetic private recovery leaves on the scoped official
disposable guest. No force-stop/process-death or fixture mutation here."""
from pathlib import Path
import argparse,json,time
import paper_android_active_journal_observer as O

def initial(guest,boot,d):
    raw,x=O.leaves(guest,boot)
    O.require(x["pid"] is None and all(v is None for v in raw.values()),"Actual fresh recovery fixture guest not empty")
    O.persist(d,"initial",raw,x)

def observe(guest,boot,d):
    retained={};seen=False;stop=d/"observer-stop";deadline=time.monotonic()+1300
    with (d/"host-observations.jsonl").open("x") as stream:
        while time.monotonic()<deadline and not stop.exists():
            try:
                prior,first=O.leaves(guest,boot)
                raw,x=O.leaves(guest,boot)
                if prior!=raw or x["pid"]!=first["pid"]:raise O.SnapshotRaced("Actual stable media snapshot changed")
            except O.SnapshotRaced:time.sleep(.15);continue
            seen=True
            for key,data in raw.items():
                if data is None:continue
                h=O.digest(data);name=key+":"+h
                if name not in retained:
                    O.require(len(retained)<48 and sum(retained.values())+len(data)<=128*1024*1024,"Actual synthetic observation budget exceeded")
                    O.write_once(d,f"host-observed-{key}-{h}.json",data);retained[name]=len(data)
            stream.write(json.dumps(x,sort_keys=True)+"\n");stream.flush();time.sleep(.3)
    O.require(seen and stop.is_file(),"Actual independent media Cancel observer did not complete")
    O.write_json(d,"host-observed-retained.json",retained)

def after(guest,boot,d):
    raw,x=O.leaves(guest,boot)
    O.persist(d,"after",raw,x)
    O.require(raw["notebook"] is not None and raw["journal"] is not None and all(raw[k] is None for k in ("explicit","media")),"Actual final media Cancel cleanup not observed")

if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("mode",choices=("initial","observe","after"));p.add_argument("guest");p.add_argument("boot");p.add_argument("directory",type=Path);a=p.parse_args()
    O.require(a.guest==O.GUEST and O.UUID.fullmatch(a.boot) and a.directory.is_dir() and not a.directory.is_symlink(),"Wrong exact disposable guest or evidence directory")
    {"initial":initial,"observe":observe,"after":after}[a.mode](a.guest,a.boot,a.directory)
