#!/usr/bin/env python3
"""Read-only, exact fresh disposable Android app synthetic safety scope.
Only existing notebook leaf and two known SharedPreferences XML files; never
arbitrary provider storage, user notes, broad data or app writes."""
from pathlib import Path
import argparse,json,re,shlex,time
import paper_android_active_journal_observer as O
PREFS={"appearance":"grapsee.appearance.xml","profile":"paper-profile.xml"}
def read_pref(guest,key):
    O.require(key in PREFS,"Outside scoped synthetic preference leaf")
    path="shared_prefs/"+PREFS[key];cap=1024*1024
    script=(f"if [ -L shared_prefs ] || [ -L {path} ]; then exit 23; "
            f"elif [ ! -e {path} ]; then printf 'MISSING\\n'; "
            f"elif [ -f {path} ]; then n=$(stat -c %s {path}) || exit 25; "
            "case $n in ''|*[!0-9]*) exit 26;; esac; "
            f"[ \"$n\" -gt 0 ] && [ \"$n\" -le {cap} ] || exit 27; "
            f"printf 'PRESENT:%s\\n' \"$n\"; cat {path}; else exit 24; fi")
    actual=O.adb(guest,"shell","-T","run-as "+O.PACKAGE+" sh -c "+shlex.quote(script),allow_failure=True)
    if actual.returncode or actual.stderr:raise RuntimeError("Actual scoped preference read failed (status=%s stderrBytes=%s)"%(actual.returncode,len(actual.stderr)))
    if actual.stdout==b"MISSING\n":return None
    header,sep,data=actual.stdout.partition(b"\n");match=re.fullmatch(rb"PRESENT:(\d+)",header)
    O.require(sep and match is not None and 0<int(match.group(1))<=cap,"Actual scoped preference read markers invalid")
    if len(data)!=int(match.group(1)):raise O.SnapshotRaced("Actual preferences changed during exact read")
    return data
def snapshot(guest,boot,case):
    O.require(O.boot_id(guest)==boot,"Actual disposable guest changed")
    first=O.actual_process(guest)
    raw={"notebook":O.leaf(guest,"notebook")}
    if case=="settings":raw.update({k:read_pref(guest,k) for k in PREFS})
    second=O.actual_process(guest)
    if first!=second:raise O.SnapshotRaced("Actual process changed during exact scoped read")
    O.require(O.boot_id(guest)==boot,"Actual disposable guest boot changed")
    return raw,dict(guest=guest,bootId=boot,monotonicNs=time.monotonic_ns(),pid=second[0],processRows=second[1],private={k:O.digest(v) for k,v in raw.items()})
def point(guest,boot,d,case,when):
    before,x=snapshot(guest,boot,case);actual,y=snapshot(guest,boot,case)
    O.require(before==actual and x["pid"]==y["pid"],"Actual stable independent before/after snapshot changed")
    O.require(actual["notebook"] is None,"Unexpected private notebook mutation in synthetic core-only scope")
    if when=="before":O.require(y["pid"] is None and all(v is None for v in actual.values()),"Actual fresh synthetic app state not empty")
    for key,v in actual.items():
        if v is not None:O.write_once(d,f"host-{when}-{key}.xml",v)
    O.write_json(d,f"host-{when}.json",y)
def current_native_start(guest):
    # Actual fixed nonpersonal instrumentation marker, only this synthetic trace.
    # Do not attribute a sample before Home is actually observed or after final PASS.
    x=O.adb(guest,"logcat","-d","-b","main","-v","brief","-s","PaperSettingsIntegrity:I","*:S").stdout.decode("utf-8")
    logs=[line for line in x.splitlines() if line.startswith("I/PaperSettingsIntegrity(")]
    if not logs:return None
    if len(logs)!=1:return None
    m=re.fullmatch(r"I/PaperSettingsIntegrity\(\s*(\d+)\): actual-observing pid=(\d+) uptime=(\d+)",logs[0])
    if m and m.group(1)==m.group(2):return dict(pid=int(m.group(1)),uptime=int(m.group(3)))
    return None
def observe(guest,boot,d):
    stop=d/"observer-stop";deadline=time.monotonic()+1000;retained={};seen=False
    with (d/"host-observations.jsonl").open("x") as stream:
        while not stop.exists() and time.monotonic()<deadline:
            try:
                start=current_native_start(guest)
                a,x=snapshot(guest,boot,"settings");raw,y=snapshot(guest,boot,"settings")
                end=current_native_start(guest)
                if a!=raw or x["pid"]!=y["pid"]:raise O.SnapshotRaced("Actual preferences changed during stable read")
            except O.SnapshotRaced:
                time.sleep(.15);continue
            O.require(raw["notebook"] is None,"Unexpected actual notebook write in settings scope")
            y["observingMarker"]=start if start==end and start is not None and start["pid"]==y["pid"] else None
            for k,v in raw.items():
                if v is None:continue
                key=k+":"+O.digest(v)
                if key not in retained:
                    O.require(len(retained)<24 and sum(retained.values())+len(v)<=4*1024*1024,"Actual preference observation budget exceeded")
                    O.write_once(d,f"host-observed-{k}-{O.digest(v)}.xml",v);retained[key]=len(v)
            stream.write(json.dumps(y,sort_keys=True)+"\n");stream.flush();seen=True;time.sleep(.25)
    O.require(seen and stop.is_file(),"Actual independent settings observation incomplete")
    O.write_json(d,"host-observed-inventory.json",retained)
if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("mode",choices=("before","observe","after"));p.add_argument("guest");p.add_argument("boot");p.add_argument("directory",type=Path);p.add_argument("case",choices=("settings","attachment"));a=p.parse_args()
    O.require(a.guest==O.GUEST and O.UUID.fullmatch(a.boot) and a.directory.is_dir() and not a.directory.is_symlink(),"Wrong actual isolated guest/directory")
    if a.mode=="observe":
        O.require(a.case=="settings","No extra private preference observer in attachment scope");observe(a.guest,a.boot,a.directory)
    else:point(a.guest,a.boot,a.directory,a.case,a.mode)
