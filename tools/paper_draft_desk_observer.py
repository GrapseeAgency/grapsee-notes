#!/usr/bin/env python3
"""Read only the known synthetic Draft Desk app's private leaf files on its
fresh runner-owned guest. The test and observer never write app data."""
from __future__ import annotations
import hashlib
import json
import os
import plistlib
from xml.etree import ElementTree as ET
from pathlib import Path
import re
import shlex
import stat
import subprocess
import sys
import time

PKG="com.grapsee.notes"
NAMES={
    "android":{"draft":"saved-editor-draft.json","media":"handoff-editor-draft.json","notebook":"notes-v1.json"},
    "iphone":{"draft":"editor-draft.json","media":"editor-handoff.json","notebook":"notes-v1.json"},
}
MAX_BYTES=16*1024*1024

def command(args,timeout=10,allow_failure=False):
    result=subprocess.run(args,stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=timeout)
    if result.returncode and not allow_failure:
        raise RuntimeError("Actual scoped command failed: "+args[0]+" "+str(result.returncode))
    return result

def read_android_path(guest,path):
    if path not in {"files/"+n for n in NAMES["android"].values()} | {"shared_prefs/paper-draft-desk.xml"}:
        raise ValueError("Not an authorized synthetic leaf")
    script=f"if [ -L {path} ]; then exit 23; elif [ ! -e {path} ]; then printf 'MISSING\\n'; elif [ -f {path} ]; then printf 'PRESENT\\n'; cat {path}; else exit 24; fi"
    # ADB exec-out escapes individual arguments itself. A pre-quoted sh -c
    # script then becomes a literal quoted command and exec-out does not
    # propagate the remote exit status. Use shell protocol v2 with no PTY:
    # one remote command string, exactly one shlex quoting boundary, real
    # remote status and distinct stderr, preserving exact binary stdout.
    remote="run-as "+PKG+" sh -c "+shlex.quote(script)
    result=command(["adb","-s",guest,"shell","-T",remote],allow_failure=True)
    if result.returncode!=0 or result.stderr:
        raise RuntimeError(f"Actual Android run-as leaf command failed (status={result.returncode}, stderrBytes={len(result.stderr)})")
    if result.stdout==b"MISSING\n":return None
    if not result.stdout.startswith(b"PRESENT\n"):raise RuntimeError("Actual Android run-as leaf read not established")
    data=result.stdout[8:]
    if not data or len(data)>MAX_BYTES:raise ValueError("Actual private leaf outside synthetic scope")
    return data

def read_android(guest,name):return read_android_path(guest,"files/"+name)

def ios_container(guest,timeout=10):
    result=command(["xcrun","simctl","get_app_container",guest,PKG,"data"],timeout=timeout,allow_failure=True)
    if result.returncode:return None
    path=Path(result.stdout.decode("utf-8").strip())
    # Only the exact path returned for the exact owned simulator. Do not
    # follow data-directory symlinks or accept a different device.
    if not path.is_absolute() or guest.lower() not in str(path).lower() or not path.is_dir():
        raise RuntimeError("Unexpected actual iPhone data container")
    return path

def read_iphone_path(container,path):
    if container is None:return None
    base=path.parent
    if not path.exists() and not path.is_symlink():return None
    if any(p.is_symlink() for p in (base.parent.parent,base.parent,base,path)):
        raise ValueError("Unsafe actual app-private leaf")
    fd=os.open(path,os.O_RDONLY|os.O_NOFOLLOW)
    try:
        info=os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or not 0<info.st_size<=MAX_BYTES:
            raise ValueError("Actual private leaf outside synthetic scope")
        with os.fdopen(fd,"rb",closefd=False) as stream:data=stream.read(MAX_BYTES+1)
        if len(data)!=info.st_size:raise ValueError("Actual private leaf changed during read")
        return data
    finally:os.close(fd)

def read_iphone(container,name):
    return read_iphone_path(container,container/"Library"/"Application Support"/"GrapseePaperBatchD"/name)

def preview_pref(platform,guest,container):
    if platform=="android":
        data=read_android_path(guest,"shared_prefs/paper-draft-desk.xml")
        if data is None:return None
        root=ET.fromstring(data)
        values=[x for x in root if x.get("name")=="show-body-preview"]
        if not values:return None
        if len(values)!=1 or values[0].tag!="boolean" or values[0].get("value") not in ("true","false"):raise ValueError("Actual Android privacy preference malformed")
        return values[0].get("value")=="true"
    data=read_iphone_path(container,container/"Library"/"Preferences"/"com.grapsee.notes.plist")
    if data is None:return None
    value=plistlib.loads(data).get("grapsee.paper.draftWidget.preview")
    if value is not None and type(value) is not bool:raise ValueError("Actual iPhone privacy preference malformed")
    return value

def process_iphone(guest):
    result=command(["xcrun","simctl","spawn",guest,"launchctl","list"])
    lines=result.stdout.decode("utf-8").splitlines()
    if not lines or not re.fullmatch(r"PID\s+Status\s+Label",lines[0].strip()):
        raise RuntimeError("Actual launchctl process list unavailable")
    # Only exact main app service, never XCTest, other installed apps or
    # process-name substring matches.
    matching=[]
    for line in lines[1:]:
        parts=line.split(None,2)
        if len(parts)!=3:continue
        pid,_,label=parts
        if re.fullmatch(r"UIKitApplication:com[.]grapsee[.]notes\[[^\]]+\](?:\[[^\]]+\])*",label) or re.fullmatch(r"application[.]com[.]grapsee[.]notes(?:[.][0-9]+)*",label):
            matching.append((pid,line))
    live=[(int(pid),line) for pid,line in matching if pid.isdigit() and int(pid)>0]
    if len(live)>1:raise RuntimeError("Ambiguous actual app process")
    return (live[0][0] if live else None,[x[1] for x in matching])

def snapshot(platform,guest,iphone_container_timeout=10):
    container=ios_container(guest,timeout=iphone_container_timeout) if platform=="iphone" else True
    if platform=="iphone" and container is None:return None
    def read(name):
        return read_android(guest,name) if platform=="android" else read_iphone(container,name)
    leaves={key:read(name) for key,name in NAMES[platform].items()}
    pid,process_rows=process_iphone(guest) if platform=="iphone" else (None,[])
    return leaves,pid,process_rows,preview_pref(platform,guest,container)

# A genuine Apple simulator startup may briefly hold the simctl service
# while xcodebuild begins the native test. The old official Desk runs both
# lost the entire independent observer at the first 10s container command.
# Retry ONLY that exact initial read-only command. A timeout is never absence,
# no sample/hash is manufactured, and the aggregate budget is two retries.
INITIAL_CONTAINER_RETRY=object()
class InitialIPhoneContainerProbe:
    def __init__(self):self.timeouts=0
    def read(self,guest):
        try:return snapshot("iphone",guest,iphone_container_timeout=45)
        except subprocess.TimeoutExpired as e:
            if e.cmd!=["xcrun","simctl","get_app_container",guest,PKG,"data"] or e.timeout!=45:raise
            self.timeouts+=1
            print(f"Actual initial owned iPhone container read timed out: attempt {self.timeouts}/3 after 45 seconds; no observation recorded.",file=sys.stderr,flush=True)
            if self.timeouts>=3:raise
            return INITIAL_CONTAINER_RETRY


def info(data):return None if data is None else hashlib.sha256(data).hexdigest()

def retain(dir,prefix,leaves):
    result={}
    for kind,data in leaves.items():
        result[kind]=info(data)
        if data is not None:
            path=dir/f"host-{prefix}-{kind}.json"
            if path.exists():
                if path.read_bytes()!=data:raise ValueError("Observed scoped private identity changed")
            else:path.write_bytes(data)
    return result

def main():
    platform,guest,dirname,mode=sys.argv[1:]
    assert platform in NAMES and mode in ("before","observe","after")
    directory=Path(dirname)
    if platform=="android" and guest!="emulator-5556":raise ValueError("Not the exact fresh Android guest")
    if platform=="iphone" and not re.fullmatch(r"[0-9A-Fa-f-]{36}",guest):raise ValueError("Bad exact iPhone UDID")
    if mode!="observe":
        snap=snapshot(platform,guest)
        if snap is None:raise RuntimeError("No actual private app container")
        leaves,pid,process_rows,preview=snap
        actual=retain(directory,mode,leaves)
        (directory/f"host-{mode}.json").write_text(json.dumps(dict(guest=guest,private=actual,pid=pid,processRows=process_rows,preview=preview))+"\n")
        if mode=="before" and platform=="android" and any(v is not None for v in leaves.values()):
            raise ValueError("Disposable Android app was not empty")
        return
    deadline=time.monotonic()+2400
    seen=False;prior=None;initial_probe=InitialIPhoneContainerProbe()
    with (directory/"host-observations.jsonl").open("x") as stream:
        while time.monotonic()<deadline and not (directory/"observer-stop").exists():
            snap=initial_probe.read(guest) if platform=="iphone" and not seen else snapshot(platform,guest)
            if snap is INITIAL_CONTAINER_RETRY:
                time.sleep(1);continue
            if snap is None:
                if seen:raise RuntimeError("Actual installed private app container disappeared")
                time.sleep(1);continue
            seen=True
            leaves,pid,process_rows,preview=snap
            state=dict(guest=guest,monotonicNs=time.monotonic_ns(),private={k:info(v) for k,v in leaves.items()},pid=pid,processRows=process_rows,preview=preview)
            stream.write(json.dumps(state)+"\n");stream.flush()
            if leaves["media"] is not None:raise ValueError("Unrequested media checkpoint appeared")
            stable=tuple(state["private"].values())==prior
            if stable and leaves["draft"] is not None and not (directory/"host-checkpoint-draft.json").exists():
                retain(directory,"checkpoint",leaves)
            # Actual fixture notebook before any new explicit draft; no
            # synthetic copy or assumption of a default record count.
            if stable and platform=="iphone" and leaves["draft"] is None and leaves["notebook"] is not None and not (directory/"host-before-notebook.json").exists():
                retain(directory,"before",leaves)
            prior=tuple(state["private"].values())
            time.sleep(0.8)
    if not seen or not (directory/"observer-stop").is_file():raise RuntimeError("Actual observation did not finish")

if __name__=="__main__":main()
