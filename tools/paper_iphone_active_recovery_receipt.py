#!/usr/bin/env python3
"""Strict actual two-process iPhone active editor recovery receipt. Every
native action and raw observation is scoped to the same disposable simulator;
synthetic receipt tests provide no native or canonical credit."""
from pathlib import Path
import argparse,hashlib,json,re,math
from paper_d_offline_smoke_receipt import strict_json,png_pixels
import paper_draft_desk_receipt as D
from paper_iphone_active_recovery_observer import APP,RUNNER,NAMES,ORIGINAL_TITLE,ORIGINAL_BODY,TITLE,BODY,B_TITLE,B_BODY
require,raw,fields,obj,b,digest,same_id=D.require,D.raw,D.fields,D.obj,D.bytes_file,D.digest,D.same_id
WORKFLOW='.github/workflows/paper-iphone-active-recovery-evidence.yml'
TEST='ios/UITests/PaperBatchDJourneyUITests.swift'
METHOD={'phase1':'testActualActiveRecoveryPhase1HostTermination','phase2':'testActualActiveRecoveryPhase2Resume'}
STAGES={'phase1':['initial-home','A-saved','latest-protected','background-ready','host-terminated'],'phase2':['startup-offer','later-home','B-blocked','B-saved','desk-recovery','desk-offer','resumed-A','A-saved-final','final-empty-desk','reopened-A','reopened-B']}
FOREGROUND={'phase1':STAGES['phase1'][:3],'phase2':STAGES['phase2']}
TOKEN={'initial-home':('new-note',),'later-home':('new-note',),'A-saved':('expanded-detail','detail-title-resting',ORIGINAL_TITLE),'latest-protected':('note-title','note-body',TITLE,'Recovered field','Recovery copy saved'),'startup-offer':('active-editor-recovery-offer','Later','Resume'),'B-blocked':('note-title','note-body',B_TITLE,'Earlier recovery copy kept; this editor is not protected yet'),'B-saved':('expanded-detail','detail-title-resting',B_TITLE),'desk-recovery':('paper-draft-desk-active-recovery-title','paper-draft-desk-review-active-recovery',TITLE),'desk-offer':('active-editor-recovery-offer','Resume'),'resumed-A':('note-title','note-body',TITLE,'Recovered field','Recovery copy saved'),'A-saved-final':('expanded-detail','detail-title-resting',TITLE),'final-empty-desk':('paper-draft-desk-empty','paper-draft-desk-new'),'reopened-A':('expanded-detail','detail-title-resting',TITLE,'Recovered field'),'reopened-B':('expanded-detail','detail-title-resting',B_TITLE,'Independent writing')}

def eq(a,b):return json.dumps(a,sort_keys=True,ensure_ascii=False)==json.dumps(b,sort_keys=True,ensure_ascii=False)
def projection(v,exclude):return {k:x for k,x in v.items() if k not in exclude}
def verify_source(root,revision):
    before=obj(root/'source-manifest-before.json');after=obj(root/'source-manifest-after.json')
    require(before==after and before.get('revision')==revision and before.get('platform')=='iphone','Actual tracked iPhone source changed')
    files=before.get('files');require(isinstance(files,dict) and len(files)>100,'Actual full iPhone source manifest absent')
    for path,row in files.items():
        require((path.startswith(('ios/','tools/')) or path==WORKFLOW) and not Path(path).is_absolute() and '..' not in Path(path).parts,'Out-of-scope source inventory')
        require(set(row)=={'blob','sha256','bytes','mode'} and re.fullmatch(r'[0-9a-f]{40}',row['blob']) and D.HEX.fullmatch(row['sha256']) and type(row['bytes']) is int and row['bytes']>=0 and row['mode'] in ('100644','100755'),'Actual tracked source row invalid')
    required={WORKFLOW,TEST,'tools/paper_iphone_active_recovery_source_proof.py','tools/paper-iphone-active-recovery-case.sh','tools/paper_iphone_active_recovery_observer.py','tools/paper_iphone_active_recovery_receipt.py','tools/test_paper_iphone_active_recovery_receipt.py','ios/Sources/NotesCore/ActiveEditorRecovery.swift','ios/App/EditorHost.swift','ios/App/NotesApp.swift'}
    require(required<=set(files),'Actual journal/native observer/receipt/workflow source missing')
    return dict(count=len(files),sha256=digest(b(root/'source-manifest-before.json')),nativeTest=files[TEST])

def row(value,guest):
    require(isinstance(value,dict) and set(value)=={'guest','container','monotonicNs','pid','processRows','private'} and value['guest']==guest and type(value['monotonicNs']) is int and value['monotonicNs']>0,'Actual same simulator sample invalid')
    same_id(value['container']);pid=value['pid'];rows=value['processRows'];live=[]
    require(isinstance(rows,list) and len(rows)<=4,'Actual package process rows invalid')
    for r in rows:
        m=re.fullmatch(r'(-|\d+)\s+-?\d+\s+(?:UIKitApplication:com[.]grapsee[.]notes\[[^\]]+\](?:\[[^\]]+\])*|application[.]com[.]grapsee[.]notes(?:[.][0-9]+)*)',r.strip())
        require(m,'Actual unrelated process row');
        if m[1].isdigit():live.append(int(m[1]))
    require((pid is None and not live) or type(pid) is int and pid>0 and live==[pid],'Actual exact app PID row differs')
    private=value['private'];require(set(private)==set(NAMES) and all(x is None or isinstance(x,str) and D.HEX.fullmatch(x) for x in private.values()),'Actual scoped raw hashes malformed')
    require(private['media'] is None and private['draft'] is None,'Unexpected explicit/media checkpoint in ordinary journal scope')
    return value

def point(d,label,guest):
    x=row(obj(d/f'host-{label}.json'),guest);data={}
    for kind,h in x['private'].items():
        p=d/f'host-{label}-{kind}.json'
        if h is None:require(not p.exists(),'Unexpected raw absent leaf artifact');data[kind]=None
        else:data[kind]=b(p);require(digest(data[kind])==h,'Actual independently read raw hash mismatch')
    return x,data

def samples(d,phase,guest):
    rows=[row(strict_json(line.encode()),guest) for line in raw(d/f'host-{phase}-observations.jsonl').splitlines()]
    require(rows and all(a['monotonicNs']<z['monotonicNs'] for a,z in zip(rows,rows[1:])),'Actual continuous observation order absent')
    files={};inventory={}
    for x in rows:
        for kind,h in x['private'].items():
            if h is None:continue
            key=kind+':'+h
            if key in files:continue
            p=d/f'host-{phase}-{kind}-{h}.json';data=b(p);require(digest(data)==h,'Actual retained scoped raw sample mismatch');files[key]=data;inventory[key]=len(data)
    require(eq(obj(d/f'host-{phase}-retained.json'),inventory),'Actual retained raw inventory differs')
    actual={p.name for p in d.glob(f'host-{phase}-*-*.json')};expected={f'host-{phase}-{k}-{h}.json' for k,h in (x.split(':') for x in files)}
    require(actual==expected,'Actual content-addressed sample file inventory differs')
    return rows,files

def decoded(data):return None if data is None else strict_json(data)
def note_map(book):return D.actual_notes(book)
def note_exact(n,ident,title,body):
    require(same_id(n.get('id'),ident)==ident.lower() and n.get('title')==title and n.get('body')==body and not n.get('attachments') and not n.get('stickerPlacements') and n.get('richVersion')==1 and not n.get('richRuns') and not n.get('tags') and not n.get('pinned') and not n.get('favorite') and not n.get('archived') and n.get('folderId') is None and n.get('kind') in (None,'note') and n.get('customCover') is None,'Actual exact ordinary synthetic note differs')
    require(type(n.get('updatedAt')) in (int,float) and math.isfinite(n['updatedAt']),'Actual note update timestamp absent')
def book_fields(book):return projection(book,{'notes','version','revisions'})
def journal(data):
    j=decoded(data);require(isinstance(j,dict) and set(j)=={'version','recovery'} and j['version']==1,'Actual active editor journal schema differs');r=j['recovery']
    require(set(r)=={'sessionID','sequence','draft'} and type(r['sequence']) is int and r['sequence']>0,'Actual unexpected independent active editor owner/base');same_id(r['sessionID']);return r

def prove_records(d,g,ready):
    guest=g['udid'];p1=ready['appPid'];initial=obj(d/'host-initial.json')
    require(initial.get('guest')==guest and set(initial)=={'guest','appContainerAbsent','runnerContainerAbsent','processAbsent','monotonicNs'} and all(initial[k] is True for k in ('appContainerAbsent','runnerContainerAbsent','processAbsent')) and type(initial['monotonicNs']) is int,'Actual fresh no app/runner process proof absent')
    first,old_raw=point(d,'phase1',guest);before,before_raw=point(d,'before-terminate',guest);stopped,stop_raw=point(d,'after-terminate',guest);final,final_raw=point(d,'after-phase2',guest)
    require(first['pid']==before['pid']==p1 and stopped['pid'] is None and old_raw==before_raw==stop_raw and first['container']==before['container']==stopped['container']==final['container'] and initial['monotonicNs']<first['monotonicNs']<before['monotonicNs']<stopped['monotonicNs']<final['monotonicNs'],'Actual same-container exact old app termination/raw order differs')
    require(old_raw['journal'] is not None and old_raw['notebook'] is not None and final_raw['notebook'] is not None and final_raw['journal'] is None,'Actual final journal removal or protected raw missing')
    term=obj(d/'host-terminate.json');require(term==dict(guest=guest,package=APP,oldAppPid=p1,actualCommand='xcrun simctl terminate '+guest+' '+APP,status=0) and not (d/'host-terminate-stderr.txt').read_bytes() and (d/'host-terminate-stdout.txt').is_file(),'Actual one deliberate host app termination not proven')
    old=decoded(old_raw['notebook']);old_notes=note_map(old);j=journal(old_raw['journal']);a=same_id(j['draft']['id']);require(a in old_notes,'Actual recovery owner not in prior notebook');original=old_notes[a];note_exact(original,a,ORIGINAL_TITLE,ORIGINAL_BODY)
    draft=j['draft'];require(eq(draft.get('original'),original) and draft.get('title')==TITLE and draft.get('body')==BODY and draft.get('attachments')==[] and not draft.get('stickerPlacements'),'Actual latest exact Unicode protected A/raw original differs')
    phase1,raw1=samples(d,'phase1',guest);phase2,raw2=samples(d,'phase2',guest)
    require(all(x['container']==first['container'] and x['pid'] in (None,p1) for x in phase1) and initial['monotonicNs']<phase1[0]['monotonicNs']<before['monotonicNs'] and stopped['monotonicNs']<phase2[0]['monotonicNs']<=phase2[-1]['monotonicNs']<final['monotonicNs'],'Actual first/second independent observation interval differs')
    pids={x['pid'] for x in phase2 if x['pid'] is not None};require(len(pids)==1 and p1 not in pids,'Actual new process distinct from exact terminated app not established');p2=next(iter(pids));require(final['pid'] in (None,p2) and all(x['container']==first['container'] for x in phase2),'Actual later same container/process differs')
    base=None
    for x in phase1:
        h=x['private']['notebook']
        if h:
            book=decoded(raw1['notebook:'+h]);n=note_map(book)
            if a not in n and len(n)==30:base=book;break
    require(base is not None,'Actual starting D fixture raw notebook not independently observed');base_notes=note_map(base);require(len(old_notes)==31 and set(old_notes)==set(base_notes)|{a} and all(eq(old_notes[k],v) for k,v in base_notes.items()) and eq(book_fields(base),book_fields(old)),'Actual original A creation altered prior fixture notes or metadata')
    # Validate every actual sampled notebook and journal. During the first
    # native typing/erasing, only known A prefix writing can be transient.
    def prefix(value,candidates):return isinstance(value,str) and any(c.startswith(value) for c in candidates)
    first_old=False;first_protected=False
    for x in phase1:
        hashes=x['private']
        if hashes['notebook']:
            book=decoded(raw1['notebook:'+hashes['notebook']]);notes=note_map(book)
            require(set(notes) in (set(base_notes),set(old_notes)) and all(eq(notes[k],v) for k,v in base_notes.items()) and eq(book_fields(book),book_fields(base)) and eq(book.get('revisions',[]),base.get('revisions',[])),'Actual phase1 notebook changed unrelated fixture')
            if a in notes:note_exact(notes[a],a,ORIGINAL_TITLE,ORIGINAL_BODY);first_old=True
        if hashes['journal']:
            cur=journal(raw1['journal:'+hashes['journal']]);q=cur['draft'];require(same_id(q.get('id'),a)==a and prefix(q.get('title'),(ORIGINAL_TITLE,TITLE)) and prefix(q.get('body'),(ORIGINAL_BODY,BODY)) and q.get('attachments')==[] and not q.get('stickerPlacements'),'Actual unknown first-phase draft mutation')
            if q.get('original') is not None:require(eq(projection(q['original'],{'viewedAt'}),projection(original,{'viewedAt'})),'Actual phase1 earlier journal original differs')
            if hashes['journal']==digest(old_raw['journal']):first_protected=True
    require(first_old and first_protected,'Actual original/protected state missed by independent phase1 observer')
    end=decoded(final_raw['notebook']);end_notes=note_map(end);bidset=set(end_notes)-set(old_notes);require(len(bidset)==1 and set(end_notes)==set(old_notes)|bidset,'Actual final A/B note count differs');bid=same_id(next(iter(bidset)));note_exact(end_notes[bid],bid,B_TITLE,B_BODY);note_exact(end_notes[a],a,TITLE,BODY)
    require(all(eq(end_notes[k],v) for k,v in base_notes.items()) and eq(book_fields(end),book_fields(base)) and eq(projection(end_notes[a],{'title','body','updatedAt','viewedAt'}),projection(original,{'title','body','updatedAt','viewedAt'})),'Actual final A or prior note metadata changed')
    old_revs=old.get('revisions',[]);new_revs=end.get('revisions',[]);require(isinstance(old_revs,list) and isinstance(new_revs,list) and len(new_revs)==len(old_revs)+1,'Actual original revision count mismatch')
    revs={v['id']:v for v in new_revs};require(len(revs)==len(new_revs) and all(eq(revs[r['id']],r) for r in old_revs),'Actual prior history changed')
    added=[v for k,v in revs.items() if k not in {r['id'] for r in old_revs}];require(len(added)==1 and eq(projection(added[0]['note'],{'viewedAt'}),projection(original,{'viewedAt'})),'Actual one original A revision not preserved')
    old_hash=digest(old_raw['journal']);seen_start=[];seen_b=[];seen_claim=[];seen_final=[];sessions=set();b_first=None
    for i,x in enumerate(phase2):
        h=x['private'];book=decoded(raw2['notebook:'+h['notebook']]) if h['notebook'] else None;require(book is not None,'Actual recreated/missing app notebook during second phase')
        notes=note_map(book);require(set(notes) in (set(old_notes),set(end_notes)) and all(eq(notes[k],v) for k,v in base_notes.items()) and eq(book_fields(book),book_fields(base)),'Actual unrelated second-phase notebook mutation')
        if notes[a]['title']==ORIGINAL_TITLE:note_exact(notes[a],a,ORIGINAL_TITLE,ORIGINAL_BODY)
        else:note_exact(notes[a],a,TITLE,BODY);require(bid in notes,'Actual recovered A prematurely published')
        if bid in notes:
            note_exact(notes[bid],bid,B_TITLE,B_BODY)
            if b_first is None:b_first=notes[bid]
            require(eq(projection(notes[bid],{'viewedAt'}),projection(b_first,{'viewedAt'})),'Actual unrelated B metadata changed')
        if h['journal']:
            current=journal(raw2['journal:'+h['journal']]);require(eq(projection(current,{'sessionID'}),projection(j,{'sessionID'})),'Actual recovered journal writing/base/sequence changed')
            if h['journal']!=old_hash:
                require(current['sessionID']!=j['sessionID'],'Actual raw journal changed without true claim');sessions.add(current['sessionID'])
            if x['pid']==p2 and h['journal']==old_hash and bid not in notes:seen_start.append(i)
            if x['pid']==p2 and h['journal']==old_hash and bid in notes and notes[a]['title']==ORIGINAL_TITLE:seen_b.append(i)
            if x['pid']==p2 and h['journal']!=old_hash and bid in notes and notes[a]['title']==ORIGINAL_TITLE:seen_claim.append(i)
        elif x['pid']==p2 and bid in notes and notes[a]['title']==TITLE:seen_final.append(i)
    require(seen_start and seen_b and seen_claim and len(sessions)==1 and seen_start[0]<seen_b[0]<seen_claim[0] and (not seen_final or seen_claim[0]<seen_final[0]) and b_first is not None,'Actual second process original/Later/B/claim/final sequence missing')
    require(eq(projection(end_notes[bid],{'viewedAt'}),projection(b_first,{'viewedAt'})),'Actual final B was altered while saving A')
    return dict(oldPid=p1,newPid=p2,container=first['container'],noteId=a,separateNoteId=bid,originalSessionID=j['sessionID'],claimedSessionID=next(iter(sessions)),sequence=j['sequence'],rawNotebookBeforeSHA256=digest(old_raw['notebook']),rawJournalSHA256=old_hash,rawFinalNotebookSHA256=digest(final_raw['notebook']),actualPhase1Samples=len(phase1),actualPhase2Samples=len(phase2),unchangedOriginalSamples=len(seen_start),unchangedWhileBSavedSamples=len(seen_b),actualClaimSamples=len(seen_claim),actualAllRecoveryFilesAbsent=True,fixtureNoteCount=len(base_notes),actualPreservedHistory=True)

def original_result_bundle(d):
    bundle=d/'Native.xcresult';require(bundle.is_dir() and not bundle.is_symlink(),'Actual full original XCResult bundle missing');files={}
    for p in sorted(bundle.rglob('*')):
        require(not p.is_symlink(),'Unsafe actual XCResult bundle path')
        if p.is_file():
            with p.open('rb') as stream:files[str(p.relative_to(bundle))]=dict(bytes=p.stat().st_size,sha256=hashlib.file_digest(stream,'sha256').hexdigest())
        else:require(p.is_dir(),'Unexpected actual XCResult bundle entry')
    require('Info.plist' in files and len(files)>2 and sum(x['bytes'] for x in files.values())>0 and eq(obj(d/'actual-xcresult-inventory.json'),files),'Actual complete original XCResult file inventory/hash differs')
    return dict(fileCount=len(files),bytes=sum(x['bytes'] for x in files.values()),inventorySHA256=digest(b(d/'actual-xcresult-inventory.json')))

def native_phase(d,phase,g,pid,background):
    method=METHOD[phase];require(fields(d/'instrument-request.txt')=={'method':method,'theme':g['theme']} and D.native_iphone_pass(d),'Actual exact single iPhone XCTest failed: '+phase)
    log=raw(d/'test.log');require(re.search(r"(?m)^\s*Test Case '-\[(?:[^ ]+[.])?PaperBatchDJourneyUITests "+method+r"\]' passed ",log),'Actual exact native method log absent')
    summary=obj(d/'actual-xcresult-summary.json')
    for key,n in (('totalTestCount',1),('passedTests',1),('failedTests',0),('skippedTests',0)):require(type(summary.get(key)) is int and summary[key]==n,'Actual native result count differs')
    require(summary.get('result')=='Passed' and not summary.get('testFailures') and summary.get('expectedFailures',0)==0,'Actual clean native result absent')
    cfg=summary.get('devicesAndConfigurations');require(isinstance(cfg,list) and len(cfg)==1 and cfg[0].get('device',{}).get('deviceId')==g['udid'] and cfg[0]['device'].get('modelName')=='iPhone 16' and cfg[0]['device'].get('platform')=='iOS Simulator','Actual native result simulator differs')
    cases=list(D.component('paper-storage-iphone-receipt').case_nodes(obj(d/'actual-xcresult-tests.json')))
    require(len(cases)==1 and cases[0][0].get('result')=='Passed' and any('PaperBatchDJourneyUITests' in x for x in cases[0][1]) and any(str(cases[0][0].get(k,'')).removesuffix('()').split('/')[-1].split('.')[-1]==method for k in ('name','nodeIdentifier')),'Actual native result method differs')
    stage_results={};orientation=D.component('paper_iphone_capture_orientation');expected_markers=[]
    for stage in STAGES[phase]:
        stem='diagnostic-paper-active-recovery-'+phase+'-'+stage;mark='PAPER_ACTIVE_RECOVERY_NATIVE '+phase+' '+stage
        if stage=='background-ready':mark+=' state='+background
        if stage=='host-terminated':mark+=' state=notRunning'
        expected_markers.append(mark)
        attach=D.attachment(d,stem+'-stage','.txt');require(raw(attach).strip()==mark,'Actual exact native stage marker differs: '+stage)
        proof=dict(stageSHA256=digest(b(attach)))
        if stage in FOREGROUND[phase]:
            pic=D.attachment(d,stem,'.png');hier=D.attachment(d,stem+'-hierarchy','.txt');h=raw(hier)
            require(h.startswith('NONCANONICAL actual foreground active-editor recovery '+phase+' '+stage+'\n'),'Actual foreground hierarchy stage differs')
            pids=re.findall(r"(?m)^(?:Optional\()?Attributes: Application, [^\n]*?pid: (\d+), label: 'Grapsee Notes'\s*$",h);require(pids==[str(pid)],'Actual native foreground hierarchy app process differs: '+stage)
            windows=re.findall(r"(?m)^\s*Window \(Main\),[^\n]*?\{\{([-0-9.]+),\s*([-0-9.]+)\},\s*\{([0-9.]+),\s*([0-9.]+)\}\}\s*$",h)
            require(len(windows)==1 and tuple(map(float,windows[0]))==(0.0,0.0,393.0,852.0),'Actual unique portrait Main Window missing')
            require(all(token in h for token in TOKEN.get(stage,())),'Actual foreground current state hierarchy missing: '+stage)
            if stage=='desk-recovery':require(BODY not in h and 'paper-draft-desk-saved-preview' not in h,'Actual hidden recovery preview leaked')
            if stage=='final-empty-desk':require('paper-draft-desk-active-recovery-title' not in h and TITLE not in h,'Actual journal still offered after final real Save')
            encoded,exif,display=orientation.inspect_png(pic);require(exif in (None,1) and encoded==display and abs(display[0]-1179)<=2 and abs(display[1]-2556)<=2,'Actual portrait screenshot scale/orientation differs')
            proof.update(pngSHA256=digest(b(pic)),hierarchySHA256=digest(b(hier)),pixels=png_pixels(b(pic),*display,True),actualPid=pid)
        stage_results[stage]=proof
    # If Xcode streams the actual fixed markers, require their complete
    # exact order. XCTAttachments from the exact passing method remain the
    # authoritative native stage source when Xcode buffers stdout.
    streamed=[line.strip() for line in log.splitlines() if line.strip().startswith("PAPER_ACTIVE_RECOVERY_NATIVE ")]
    require(not streamed or streamed==expected_markers,"Actual streamed native stages differ from exact attachments")
    return dict(stages=stage_results,originalXCResult=original_result_bundle(d))

def verify_guest(d,label,build):
    g=fields(d/'guest.txt');require(set(g)=={'udid','device','runtime','theme'} and g['theme']==label and g['device'].endswith('.iPhone-16') and g['runtime'].startswith('com.apple.CoreSimulator.SimRuntime.iOS-'),'Wrong actual fresh iPhone type/theme');same_id(g['udid'])
    require(g['udid']!=build['buildDevice'],'Actual build simulator reused')
    before=strict_json(b(d/'guest-before.json'));require(isinstance(before,list) and len(before)==1 and before[0].get('udid')==g['udid'] and before[0].get('state')=='Booted' and before[0].get('isAvailable') is True,'Actual booted disposable guest absent')
    require(strict_json(b(d/'guest-after.json'))==[] and raw(d/'status.txt').strip()=='0','Actual exact guest deletion/scoped journey failed')
    require(raw(d/'preinstall-status.txt').strip().isdigit() and int(raw(d/'preinstall-status.txt').strip())!=0 and raw(d/'preinstall.log').strip(),'Actual preinstall app absence not proven')
    for n in ('appearance-before.txt','appearance-after.txt'):require(raw(d/n).strip().lower()==label.lower(),'Actual native appearance mismatch')
    require(raw(d/'content-size.txt').strip() and obj(d/'code-before.json')==obj(d/'code-after.json')==build['code'],'Actual native app/test binaries changed')
    identity=obj(d/'runner-identity.json');require(set(identity)=={'bundleID','infoSHA256','bytes'} and identity['bundleID']==RUNNER and D.HEX.fullmatch(identity['infoSHA256']) and type(identity['bytes']) is int and identity['bytes']>0,'Actual XCTest runner identity missing')
    return g

def case(d,label,build):
    g=verify_guest(d,label,build);marker=b(d/'host-phase1-ready.json');ready=strict_json(marker)
    require(set(ready)=={'schemaVersion','stage','appPid','state'} and type(ready['schemaVersion']) is int and ready['schemaVersion']==1 and ready['stage']=='phase1-background-ready' and type(ready['appPid']) is int and ready['appPid']>0 and ready['state'] in ('runningBackground','runningBackgroundSuspended') and b(d/'host-before-terminate-ready.json')==marker,'Actual exact background readiness marker differs')
    for stage in ('background-ready-json','host-terminated-ready-json'):
        attach=D.attachment(d/'phase1','diagnostic-paper-active-recovery-phase1-'+stage,'.json');require(b(attach)==marker,'Actual native runner handshake differs from external host marker')
    result=prove_records(d,g,ready);caps={phase:native_phase(d/phase,phase,g,result['oldPid'] if phase=='phase1' else result['newPid'],ready['state']) for phase in METHOD}
    return dict(passed=True,guest=g,actualBackgroundState=ready['state'],actualHostTermination=True,readySHA256=digest(marker),records=result,native=caps)

def seal(root,revision):
    errors=[];cases={}
    try:source=verify_source(root,revision);build=D.verify_iphone_build(root,revision)
    except Exception as e:source=build=None;errors.append('build: '+str(e))
    for label in ('Light','Dark'):
        try:require(build is not None,'Actual exact Apple SDK build unavailable');cases[label]=case(root/'raw'/label,label,build)
        except Exception as e:cases[label]=dict(passed=False,error=str(e));errors.append(label+': '+str(e))
    passed=[x for x in cases.values() if x['passed']];ids=[x['guest']['udid'] for x in passed]
    if len(ids)!=len(set(ids)):errors.append('Actual disposable UDID reused')
    owners=[x['records'][k].lower() for x in passed for k in ('noteId','separateNoteId','originalSessionID','claimedSessionID')]
    if len(owners)!=len(set(owners)):errors.append('Actual independent synthetic note/session owner reused')
    files={}
    for p in sorted(root.rglob('*')):
        if p.is_symlink():errors.append('Unsafe evidence symlink: '+str(p.relative_to(root)))
        elif p.is_file() and p!=root/'receipt.json':
            with p.open('rb') as stream:files[str(p.relative_to(root))]=hashlib.file_digest(stream,'sha256').hexdigest()
    return dict(format=1,revision=revision,platform='iphone',scope='actual-active-editor-recovery-two-process',gatePassed=not errors,noncanonical=True,canonicalCredit=0,physicalDevice=False,hostBuild=build,actualSource=source,cases=cases,errors=errors,rawFileSHA256=files)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--evidence',type=Path,required=True);p.add_argument('--revision',required=True);a=p.parse_args();result=seal(a.evidence,a.revision);(a.evidence/'receipt.json').write_text(json.dumps(result,sort_keys=True,indent=2)+'\n');print(json.dumps(dict(gatePassed=result['gatePassed'],errors=result['errors'])));raise SystemExit(0 if result['gatePassed'] else 1)
