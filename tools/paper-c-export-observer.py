#!/usr/bin/env python3
"""Capture exact synthetic export bytes while actual XCUI opens native Share.
Only one explicitly created disposable simulator app's temporary UUID directories,
and five fixed synthetic file names. No user/container data or external sends.
"""
import hashlib,json,pathlib,subprocess,sys,time,uuid

udid=sys.argv[1]
uuid.UUID(udid)
out=pathlib.Path(sys.argv[2]).resolve()
out.mkdir(parents=True,exist_ok=True)
expected={f"Product Roadmap.{ext}":f"diagnostic-export-Product-Roadmap.{ext}" for ext in ("pdf","txt","png","md")}
expected["A river in bloom.pdf"]="diagnostic-export-A-river-in-bloom.pdf"
captured={}
deadline=time.monotonic()+40*60
stop=out/"observer-stop"
while time.monotonic()<deadline and len(captured)<len(expected):
    if stop.exists():break
    try:
        q=subprocess.run(["xcrun","simctl","get_app_container",udid,"com.grapsee.notes","data"],capture_output=True,text=True,timeout=4)
        if q.returncode:time.sleep(.2);continue
        app=pathlib.Path(q.stdout.strip()).resolve(strict=True)
        tmp=(app/"tmp").resolve(strict=True)
        if not tmp.is_relative_to(app) or not tmp.is_dir():raise ValueError("Unexpected private simulator temporary directory")
        for name,target in expected.items():
            if name in captured:continue
            matches=[]
            for parent in tmp.iterdir():
                if parent.is_symlink() or not parent.is_dir():continue
                try:uuid.UUID(parent.name)
                except ValueError:continue
                f=parent/name
                if f.is_file() and not f.is_symlink() and f.resolve().is_relative_to(tmp):matches.append(f)
            if len(matches)>1:raise ValueError("Ambiguous synthetic export "+name)
            if not matches:continue
            f=matches[0]
            if not 0<f.stat().st_size<=32*1024*1024:continue
            a=f.read_bytes();time.sleep(.05);b=f.read_bytes()
            if a!=b or not a:continue
            dest=out/target
            with dest.open("xb") as h:h.write(a)
            assert dest.read_bytes()==a
            captured[name]=dict(name=target,bytes=len(a),sha256=hashlib.sha256(a).hexdigest())
    except (FileNotFoundError,subprocess.TimeoutExpired):
        pass
    time.sleep(.15)
with (out/"diagnostic-share-export-manifest.json").open("x") as f:json.dump(list(captured.values()),f,indent=2)
print("Observed actual export formats:",sorted(captured))
if set(captured)!=set(expected):raise SystemExit("Missing actual native share export bytes")
