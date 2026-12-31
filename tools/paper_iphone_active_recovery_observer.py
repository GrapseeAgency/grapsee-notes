#!/usr/bin/env python3
"""Exact synthetic iPhone two-process app observation. Single deliberate
simctl termination authorized ONLY after genuine XCUI background readiness
and independently verified current notebook/journal/PID on the same fresh UDID."""
from __future__ import annotations
from pathlib import Path
import argparse,hashlib,json,re,subprocess,time
from paper_d_offline_smoke_receipt import strict_json
import paper_draft_desk_observer as D
from paper_android_active_journal_observer import write_once,write_json,SnapshotRaced
APP='com.grapsee.notes'
RUNNER='com.grapsee.notes.uitests.xctrunner'
NAMES={'notebook':'notes-v1.json','journal':'editor-active-recovery.json','draft':'editor-draft.json','media':'editor-handoff.json'}
READY='paper-active-recovery-phase1-ready.json'
UUID=re.compile(r'[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}')
ORIGINAL_TITLE='Journal QA original Cafe\u0301';ORIGINAL_BODY='Original field note'
TITLE='Journal QA recovered Cafe\u0301 বসন্ত';BODY='Recovered field\nCafe\u0301 বসন্ত garden'
B_TITLE='Journal QA separate B';B_BODY='Independent writing'
def require(x,message):
    if not x:raise ValueError(message)
def digest(data):return hashlib.sha256(data).hexdigest() if data is not None else None

def container(guest,bundle):
    require(UUID.fullmatch(guest) and bundle in (APP,RUNNER),'Outside exact disposable app/runner scope')
    out=D.command(['xcrun','simctl','get_app_container',guest,bundle,'data'],allow_failure=True)
    if out.returncode:return None
    path=Path(out.stdout.decode('utf-8').strip())
    require(path.is_absolute() and path.is_dir() and not path.is_symlink() and guest.lower() in str(path).lower() and UUID.fullmatch(path.name),'Unexpected actual private simulator container')
    require(not any(x.is_symlink() for x in (path.parent,path.parent.parent,path.parent.parent.parent)),'Unsafe actual simulator container parent')
    return path

def marker(guest):
    root=container(guest,RUNNER)
    if root is None:return None
    return D.read_iphone_path(root,root/'Library'/'Caches'/READY)

def snapshot(guest):
    root=container(guest,APP)
    if root is None:return None
    first=D.process_iphone(guest)
    try:raw={k:D.read_iphone(root,v) for k,v in NAMES.items()}
    except ValueError as e:
        if str(e)=='Actual private leaf changed during read':raise SnapshotRaced(str(e)) from e
        raise
    second=D.process_iphone(guest);current=container(guest,APP)
    if first!=second or current!=root:raise SnapshotRaced('Actual app process/container changed during sample')
    return raw,dict(guest=guest,container=root.name,monotonicNs=time.monotonic_ns(),pid=second[0],processRows=second[1],private={k:digest(v) for k,v in raw.items()})

def stable(guest):
    a=snapshot(guest);z=snapshot(guest)
    if a is None and z is None:return None
    if a is None or z is None or a[0]!=z[0] or any(a[1][k]!=z[1][k] for k in ('guest','container','pid','processRows')):raise SnapshotRaced('Actual stable app sample changed')
    return z

def persist(d,prefix,raw,meta):
    for k,v in raw.items():
        if v is not None:write_once(d,f'host-{prefix}-{k}.json',v)
    write_json(d,f'host-{prefix}.json',meta)

def ready(guest):
    data=marker(guest)
    if data is None:return None
    value=strict_json(data)
    require(isinstance(value,dict) and set(value)=={'schemaVersion','stage','appPid','state'} and type(value['schemaVersion']) is int and value['schemaVersion']==1 and value['stage']=='phase1-background-ready' and type(value['appPid']) is int and value['appPid']>0 and value['state'] in ('runningBackground','runningBackgroundSuspended'),'Actual native background handshake invalid')
    actual=stable(guest)
    if actual is None:raise SnapshotRaced('Actual app unavailable after native background stage')
    raw,meta=actual
    require(meta['pid']==value['appPid'] and raw['notebook'] is not None and raw['journal'] is not None and raw['draft'] is None and raw['media'] is None,'Actual current app/private journal before termination differs')
    book=strict_json(raw['notebook']);journal=strict_json(raw['journal'])
    require(isinstance(journal,dict) and set(journal)=={'version','recovery'} and journal['version']==1,'Actual active editor recovery schema differs')
    rec=journal['recovery'];require(set(rec)=={'sessionID','sequence','draft'} and UUID.fullmatch(rec['sessionID']) and type(rec['sequence']) is int and rec['sequence']>0,'Actual protected owner or sequence invalid')
    draft=rec['draft'];ident=draft.get('id');require(isinstance(ident,str) and UUID.fullmatch(ident) and draft.get('title')==TITLE and draft.get('body')==BODY and draft.get('attachments')==[] and not draft.get('stickerPlacements'),'Actual latest synthetic writing absent')
    notes=book.get('notes');require(isinstance(notes,list) and len(notes)==31,'Actual D fixture plus original A not established')
    matches=[n for n in notes if n.get('id')==ident]
    require(len(matches)==1 and matches[0].get('title')==ORIGINAL_TITLE and matches[0].get('body')==ORIGINAL_BODY and draft.get('original')==matches[0],'Actual protected original A owner/content differs')
    if marker(guest)!=data:raise SnapshotRaced('Actual readiness handshake changed')
    return data,value,raw,meta

def initial(guest,d):
    require(container(guest,APP) is None and container(guest,RUNNER) is None and D.process_iphone(guest)[0] is None,'Actual preinstall disposable guest not fresh')
    write_json(d,'host-initial.json',dict(guest=guest,appContainerAbsent=True,runnerContainerAbsent=True,processAbsent=True,monotonicNs=time.monotonic_ns()))

def wait_ready(guest,d):
    start=time.monotonic();deadline=start+480;next_log=start;attempts=0
    while time.monotonic()<deadline:
        attempts+=1
        if time.monotonic()>=next_log:
            print(f'ACTUAL_IPHONE_BACKGROUND_READY_WAIT attempts={attempts} elapsedSeconds={int(time.monotonic()-start)}',flush=True);next_log=time.monotonic()+10
        try:actual=ready(guest)
        except SnapshotRaced:time.sleep(.2);continue
        if actual is None:time.sleep(.3);continue
        data,value,raw,meta=actual
        write_once(d,'host-phase1-ready.json',data);persist(d,'phase1',raw,meta)
        print(f'ACTUAL_IPHONE_BACKGROUND_READY_OBSERVED attempts={attempts}',flush=True);return
    raise RuntimeError('Actual genuine background readiness not observed')

def terminate(guest,d):
    # No fallback, no user/device/app selection other than the exact runner.
    original=(d/'host-phase1-ready.json').read_bytes();actual=ready(guest)
    require(actual is not None and actual[0]==original,'Actual native background readiness changed before termination')
    _,value,raw,meta=actual
    require(all(raw[k] is None or raw[k]==(d/f'host-phase1-{k}.json').read_bytes() for k in NAMES),'Actual protected bytes changed immediately before termination')
    persist(d,'before-terminate',raw,meta);write_once(d,'host-before-terminate-ready.json',original)
    require(D.process_iphone(guest)[0]==value['appPid'],'Actual app process changed before deliberate termination')
    result=D.command(['xcrun','simctl','terminate',guest,APP],timeout=20,allow_failure=True)
    write_once(d,'host-terminate-stdout.txt',result.stdout);write_once(d,'host-terminate-stderr.txt',result.stderr)
    write_json(d,'host-terminate.json',dict(guest=guest,package=APP,oldAppPid=value['appPid'],actualCommand='xcrun simctl terminate '+guest+' '+APP,status=result.returncode))
    require(result.returncode==0 and not result.stderr,'Actual authorized simulator app termination failed')
    deadline=time.monotonic()+30
    while time.monotonic()<deadline:
        if D.process_iphone(guest)[0] is None:break
        time.sleep(.2)
    else:raise RuntimeError('Actual old app process did not terminate')
    stopped=stable(guest);require(stopped is not None and stopped[0]==raw and stopped[1]['pid'] is None and stopped[1]['container']==meta['container'],'Actual termination altered durable scoped bytes or live app process remains')
    persist(d,'after-terminate',*stopped)

def observe(guest,d,phase):
    stop=d/f'observer-stop-{phase}';deadline=time.monotonic()+1200;known={};seen=False
    with (d/f'host-{phase}-observations.jsonl').open('x') as stream:
        while not stop.exists() and time.monotonic()<deadline:
            try:sample=stable(guest)
            except SnapshotRaced:time.sleep(.15);continue
            if sample is None:time.sleep(.25);continue
            raw,meta=sample
            for key,data in raw.items():
                if data is None:continue
                h=digest(data);k=key+':'+h
                if k not in known:
                    require(len(known)<120 and sum(known.values())+len(data)<=128*1024*1024,'Actual scoped synthetic observation cap exceeded')
                    write_once(d,f'host-{phase}-{key}-{h}.json',data);known[k]=len(data)
            stream.write(json.dumps(meta,sort_keys=True)+'\n');stream.flush();seen=True;time.sleep(.3)
    require(seen and stop.is_file(),'Actual independent phase observations incomplete')
    write_json(d,f'host-{phase}-retained.json',known)

def after(guest,d):
    actual=stable(guest);require(actual is not None and actual[0]['notebook'] is not None and all(actual[0][k] is None for k in ('journal','draft','media')),'Actual final durable writing/empty recovery files absent')
    persist(d,'after-phase2',*actual)

def main():
    p=argparse.ArgumentParser();p.add_argument('mode',choices=('initial','wait-ready','terminate','observe','after'));p.add_argument('guest');p.add_argument('directory',type=Path);p.add_argument('--phase',choices=('phase1','phase2'));a=p.parse_args();require(UUID.fullmatch(a.guest) and a.directory.is_dir() and not a.directory.is_symlink(),'Wrong exact simulator/evidence path')
    if a.mode=='observe':require(a.phase is not None,'Actual phase-specific observer required');observe(a.guest,a.directory,a.phase)
    else:{'initial':initial,'wait-ready':wait_ready,'terminate':terminate,'after':after}[a.mode](a.guest,a.directory)
if __name__=='__main__':main()
