#!/usr/bin/env python3
"""Read-only scoped actual journal observation and one authorized real process
stop, ONLY the fresh official disposable synthetic Android guest. No user
store, broad file read, app mutation or invented process/bytes evidence."""
from __future__ import annotations
import argparse,hashlib,json,re,shlex,subprocess,time
from pathlib import Path
from paper_d_offline_smoke_receipt import strict_json

GUEST="emulator-5556"
PACKAGE="com.grapsee.notes"
PRIVATE={"notebook":"notes-v1.json","explicit":"saved-editor-draft.json","media":"handoff-editor-draft.json","journal":"editor-active-recovery.json"}
READY="paper-active-recovery-native-ready.json"
MAX=16*1024*1024
UUID=re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")
HEX=re.compile(r"[0-9a-f]{64}")
class SnapshotRaced(Exception):pass

def require(condition,message):
    if not condition:raise ValueError(message)

def digest(data):return hashlib.sha256(data).hexdigest() if data is not None else None

def cmd(args,timeout=15,allow_failure=False):
    actual=subprocess.run(args,stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=timeout)
    if not allow_failure and (actual.returncode or actual.stderr):raise RuntimeError(f"Actual scoped Android command failed (status={actual.returncode}, stderrBytes={len(actual.stderr)})")
    return actual

def adb(guest,*args,timeout=15,allow_failure=False):
    require(guest==GUEST,"Not the exact disposable journal guest")
    return cmd(["adb","-s",guest,*args],timeout=timeout,allow_failure=allow_failure)

def boot_id(guest):
    raw=adb(guest,"shell","-T","cat /proc/sys/kernel/random/boot_id").stdout.decode().strip()
    require(UUID.fullmatch(raw),"Actual Android boot identity absent");return raw

def actual_process(guest):
    result=adb(guest,"shell","-T","ps -A -o PID,NAME")
    lines=result.stdout.decode("utf-8").splitlines()
    require(lines and re.fullmatch(r"\s*PID\s+NAME\s*",lines[0]),"Actual Android process table absent")
    rows=[]
    for line in lines[1:]:
        parts=line.split()
        if len(parts)==2 and parts[1]==PACKAGE:
            require(parts[0].isdigit() and int(parts[0])>0,"Actual main process row invalid");rows.append(line.strip())
    require(len(rows)<=1,"Ambiguous exact disposable app process")
    return (int(rows[0].split()[0]) if rows else None,rows)

def leaf(guest,name):
    if name=="ready":
        path="files/"+READY;prefix="files";private=True
    else:
        require(name in PRIVATE,"Not an authorized synthetic leaf")
        path="files/"+PRIVATE[name];prefix="files";private=True
    # Real size and regular leaf, not a glob or arbitrary path. The user-only
    # disposable package is read via run-as, with one shell quoting boundary.
    script=(f"if [ -L {prefix} ] || [ -L {path} ]; then exit 23; "
            f"elif [ ! -e {path} ]; then printf 'MISSING\\n'; "
            f"elif [ -f {path} ]; then n=$(stat -c %s {path}) || exit 25; "
            "case $n in ''|*[!0-9]*) exit 26;; esac; "
            f"[ \"$n\" -gt 0 ] && [ \"$n\" -le {MAX} ] || exit 27; "
            f"printf 'PRESENT:%s\\n' \"$n\"; cat {path}; else exit 24; fi")
    remote=("run-as "+PACKAGE+" sh -c " if private else "sh -c ")+shlex.quote(script)
    result=adb(guest,"shell","-T",remote,allow_failure=True)
    if result.returncode or result.stderr:raise RuntimeError(f"Actual scoped journal leaf read failed (status={result.returncode}, stderrBytes={len(result.stderr)})")
    if result.stdout==b"MISSING\n":return None
    header,sep,data=result.stdout.partition(b"\n");match=re.fullmatch(rb"PRESENT:(\d+)",header)
    require(sep and match is not None,"Actual journal leaf markers absent")
    expected=int(match.group(1));require(0<expected<=MAX,"Actual journal leaf exceeds synthetic scope")
    if len(data)!=expected:raise SnapshotRaced("Actual atomic leaf changed during read")
    return data

def leaves(guest,boot):
    require(boot_id(guest)==boot,"Actual guest rebooted outside requested process stop")
    first=actual_process(guest)
    raw={k:leaf(guest,k) for k in PRIVATE}
    second=actual_process(guest)
    require(boot_id(guest)==boot,"Actual guest rebooted while reading private state")
    if first!=second:raise SnapshotRaced("Actual main process changed while reading")
    return raw,dict(guest=guest,bootId=boot,monotonicNs=time.monotonic_ns(),pid=second[0],processRows=second[1],private={k:digest(v) for k,v in raw.items()})

def write_once(directory,name,data):
    path=directory/name
    with path.open("xb") as stream:stream.write(data)
    require(path.read_bytes()==data,"Actual retained raw bytes changed")

def write_json(directory,name,value):write_once(directory,name,(json.dumps(value,sort_keys=True)+"\n").encode())

def persist(directory,prefix,raw,meta):
    for k,data in raw.items():
        if data is not None:write_once(directory,f"host-{prefix}-{k}.json",data)
    write_json(directory,f"host-{prefix}.json",meta)

def actual_ready(guest,boot):
    marker=leaf(guest,"ready")
    if marker is None:return None
    ready=strict_json(marker)
    required={"pid","noteId","draftId","originalNotebookSHA256","journalSHA256","sequence","earlierSequence","sessionId","actualStopped","actualLifecycle"}
    require(isinstance(ready,dict) and set(ready)==required and type(ready["pid"]) is int and ready["pid"]>0 and ready["actualStopped"] is True and ready["actualLifecycle"]=="CREATED" and type(ready["sequence"]) is int and type(ready["earlierSequence"]) is int and ready["sequence"]>ready["earlierSequence"]>0,"Actual native STOPPED checkpoint marker incomplete")
    require(all(isinstance(ready[k],str) and UUID.fullmatch(ready[k]) for k in ("noteId","draftId","sessionId")) and all(isinstance(ready[k],str) and HEX.fullmatch(ready[k]) for k in ("originalNotebookSHA256","journalSHA256")),"Actual native STOPPED owner/hash malformed")
    raw,meta=leaves(guest,boot)
    require(meta["pid"]==ready["pid"] and meta["private"]["notebook"]==ready["originalNotebookSHA256"] and meta["private"]["journal"]==ready["journalSHA256"] and meta["private"]["explicit"] is None and meta["private"]["media"] is None,"Actual live STOPPED notebook/recovery/PID bytes differ from native marker")
    if leaf(guest,"ready")!=marker:raise SnapshotRaced("Actual private readiness marker changed during observation")
    return marker,ready,raw,meta

def initial(guest,boot,directory):
    raw,meta=leaves(guest,boot)
    require(all(x is None for x in raw.values()) and meta["pid"] is None and leaf(guest,"ready") is None,"Fresh disposable app not empty/stopped")
    persist(directory,"initial",raw,meta)
    write_json(directory,"host-initial-ready-state.json",dict(guest=guest,bootId=boot,pid=None,privateReadyPresent=False))

def wait_ready(guest,boot,directory):
    started=time.monotonic();deadline=started+480;attempts=0;next_report=started
    while time.monotonic()<deadline:
        attempts+=1
        if time.monotonic()>=next_report:
            print(f"ACTUAL_PRIVATE_READY_WAIT attempts={attempts} elapsedSeconds={int(time.monotonic()-started)}",flush=True)
            next_report=time.monotonic()+10
        try:found=actual_ready(guest,boot)
        except SnapshotRaced:time.sleep(.2);continue
        if found is None:time.sleep(.35);continue
        marker,ready,raw,meta=found
        write_once(directory,"host-phase1-ready.json",marker);persist(directory,"phase1",raw,meta)
        print(f"ACTUAL_PRIVATE_READY_OBSERVED attempts={attempts}",flush=True);return
    raise RuntimeError("Actual native STOPPED checkpoint marker was not observed")

def stop_live(guest,boot,directory):
    # Deliberately one stop, only after successful genuine native STOPPED
    # marker plus independent exact current PID/raw read on this same guest.
    original=(directory/"host-phase1-ready.json").read_bytes();found=actual_ready(guest,boot)
    require(found is not None and found[0]==original,"Actual live phase1 changed before host stop")
    _,ready,raw,meta=found
    require(all(raw[k] is None or raw[k]==(directory/f"host-phase1-{k}.json").read_bytes() for k in PRIVATE),"Actual phase1 bytes changed before host stop")
    write_once(directory,"host-immediately-before-stop-ready.json",original)
    persist(directory,"immediately-before-stop",raw,meta)
    require(actual_process(guest)[0]==ready["pid"] and boot_id(guest)==boot,"Actual target process changed before stop")
    actual=adb(guest,"shell","-T","am force-stop "+PACKAGE,allow_failure=True,timeout=20)
    write_once(directory,"host-force-stop-stdout.txt",actual.stdout);write_once(directory,"host-force-stop-stderr.txt",actual.stderr)
    write_json(directory,"host-force-stop.json",dict(guest=guest,bootId=boot,package=PACKAGE,actualPid=ready["pid"],actualCommand="am force-stop com.grapsee.notes",status=actual.returncode))
    require(actual.returncode==0 and not actual.stderr,"Actual authorized disposable force-stop failed")
    deadline=time.monotonic()+30
    while time.monotonic()<deadline:
        pid,rows=actual_process(guest)
        if pid is None:break
        time.sleep(.25)
    else:raise RuntimeError("Actual disposable app PID did not stop")
    stopped,stopped_meta=leaves(guest,boot)
    persist(directory,"after-stop",stopped,stopped_meta)
    require(stopped==raw and stopped_meta["pid"] is None and not stopped_meta["processRows"],"Actual process stop altered protected scoped bytes or app still running")
    stopped_ready=leaf(guest,"ready")
    require(stopped_ready==original and actual_process(guest)[0] is None and boot_id(guest)==boot,"Actual private readiness marker changed or process returned after stop")
    write_once(directory,"host-after-stop-ready.json",stopped_ready)

def observe(guest,boot,directory):
    known={};stop=directory/"observer-stop";deadline=time.monotonic()+1000;seen=False
    with (directory/"host-phase2-observations.jsonl").open("x") as out:
        while time.monotonic()<deadline and not stop.exists():
            try:raw,meta=leaves(guest,boot)
            except SnapshotRaced:time.sleep(.15);continue
            seen=True
            for key,data in raw.items():
                if data is None:continue
                sha=digest(data);k=(key,sha)
                if k not in known:
                    require(len(known)<40 and sum(known.values())+len(data)<=128*1024*1024,"Actual synthetic journal observation budget exceeded")
                    write_once(directory,f"host-phase2-{key}-{sha}.json",data);known[k]=len(data)
            out.write(json.dumps(meta,sort_keys=True)+"\n");out.flush();time.sleep(.4)
    require(seen and stop.is_file(),"Actual phase2 observer did not complete")
    write_json(directory,"host-phase2-retained.json",{k+":"+sha:size for (k,sha),size in known.items()})

def after(guest,boot,directory):
    raw,meta=leaves(guest,boot)
    persist(directory,"after-phase2",raw,meta)
    marker=leaf(guest,"ready")
    require(marker==(directory/"host-phase1-ready.json").read_bytes() and boot_id(guest)==boot,"Actual private readiness marker changed through phase2")
    write_once(directory,"host-after-phase2-ready.json",marker)
    require(raw["notebook"] is not None and all(raw[k] is None for k in ("journal","explicit","media")),"Actual final durable note/recovery cleanup missing")

def main():
    p=argparse.ArgumentParser();p.add_argument("mode",choices=("initial","wait-ready","stop-live","observe","after"));p.add_argument("guest");p.add_argument("boot");p.add_argument("directory",type=Path);a=p.parse_args()
    require(a.guest==GUEST and UUID.fullmatch(a.boot) and a.directory.is_dir() and not a.directory.is_symlink(),"Wrong exact disposable guest or evidence path")
    {"initial":initial,"wait-ready":wait_ready,"stop-live":stop_live,"observe":observe,"after":after}[a.mode](a.guest,a.boot,a.directory)

if __name__=="__main__":main()
