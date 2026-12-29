#!/usr/bin/env python3
"""Read-only capture of real explicit synthetic native MP4 from disposable simulator.
No access to personal app stores and no scheduling, file injection or external share.
"""
import hashlib, json, pathlib, re, shutil, struct, subprocess, sys, time
udid,output=sys.argv[1],pathlib.Path(sys.argv[2])
assert re.fullmatch(r"[0-9A-Fa-f-]{36}",udid)
stop=output/"observer-stop";final=output/"diagnostic-real-export.mp4"
assert not final.exists()
def complete(data):
    if len(data)<1024:return False
    pos=0;boxes=set()
    while pos<len(data):
        if pos+8>len(data):return False
        size,kind=struct.unpack_from(">I4s",data,pos);head=8
        if size==1:
            if pos+16>len(data):return False
            size=struct.unpack_from(">Q",data,pos+8)[0];head=16
        if size==0:size=len(data)-pos
        if size<head or pos+size>len(data):return False
        boxes.add(kind);pos+=size
    return {b"ftyp",b"moov",b"mdat"}.issubset(boxes)
app=None;last_attempt=0;until=time.monotonic()+1550
while not stop.exists() and time.monotonic()<until:
    if app is None and time.monotonic()-last_attempt>1:
        last_attempt=time.monotonic()
        r=subprocess.run(["xcrun","simctl","get_app_container",udid,"com.grapsee.notes","data"],capture_output=True,text=True,timeout=10)
        if r.returncode==0:
            app=pathlib.Path(r.stdout.strip()).resolve()
            assert udid.lower() in str(app).lower()
    if app is not None:
        temp=(app/"tmp").resolve();assert temp.is_relative_to(app)
        for d in temp.glob("Grapsee-export-*"):
            if not re.fullmatch(r"Grapsee-export-[0-9A-Fa-f-]{36}",d.name) or d.is_symlink():continue
            p=d/"A_river_in_bloom-1.mp4"
            if not p.is_file() or p.is_symlink() or p.stat().st_size>160*1024*1024:continue
            try:
                stat=p.stat();data=p.read_bytes();after=p.stat()
            except OSError:continue
            if (stat.st_size,stat.st_mtime_ns)!=(after.st_size,after.st_mtime_ns) or not complete(data):continue
            final.write_bytes(data)
            info={"name":final.name,"originalName":p.name,"bytes":len(data),"sha256":hashlib.sha256(data).hexdigest(),"source":"Actual native synthetic file emitted by explicit user-visible export in disposable Simulator"}
            (output/"diagnostic-drawing-export-manifest.json").write_text(json.dumps(info,indent=2))
            print("Observed real completed MP4 bytes",info)
            sys.exit(0)
    time.sleep(.1)
raise SystemExit("No actual completed synthetic MP4 observed. Do not claim native export.")
