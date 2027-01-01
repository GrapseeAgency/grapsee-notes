#!/usr/bin/env python3
"""Strict actual native backup Cancel/current local provider result and exact
independent original D notebook equality. No provider-file scan or independent
external-copy bytes claim; app readback status is genuine native UI evidence."""
from pathlib import Path
import argparse,hashlib,json,re
from paper_draft_desk_receipt import (require,raw,fields,obj,bytes_file,digest,same_id,actual_notes,attachment,component,verify_iphone_build,HEX)
from paper_d_offline_smoke_receipt import strict_json,png_pixels
from paper_iphone_native_status import native_iphone_pass
from paper_iphone_capture_orientation import inspect_png
WORKFLOW='.github/workflows/paper-iphone-notebook-backup-evidence.yml'
TEST='ios/UITests/PaperBatchDJourneyUITests.swift'
METHOD={'cancel':'testActualNotebookBackupCancelAndReopen','local':'testActualNotebookBackupLocalProviderSave'}
STAGES={'cancel':['cancel-initial','cancel-native-picker','cancel-native-receipt','cancel-fresh-reopened','cancel-second-picker','cancel-second-receipt'],'local':['local-provider-choice','local-provider-before-save','local-provider-result','local-provider-fresh-reopen']}
CANCEL='Export canceled. The original notebook was not changed by this operation.'
VERIFIED='Notebook copy saved and verified. The exported bytes match the prepared saved notebook exactly.'
UNVERIFIED='The provider reported that the copy was saved, but its contents could not be verified. The original notebook was not changed by this operation.'

def source(root,revision):
    v=obj(root/'source-manifest-before.json');require(v==obj(root/'source-manifest-after.json') and v.get('revision')==revision,'Actual original tracked source changed');files=v.get('files');require(isinstance(files,dict) and len(files)>100,'Actual tracked iPhone source inventory missing')
    for p,x in files.items():
        require((p.startswith(('ios/','tools/')) or p==WORKFLOW) and not Path(p).is_absolute() and '..' not in Path(p).parts and set(x)=={'blob','sha256','bytes','mode'} and re.fullmatch(r'[0-9a-f]{40}',x['blob']) and HEX.fullmatch(x['sha256']) and type(x['bytes']) is int and x['bytes']>=0 and x['mode'] in ('100644','100755'),'Actual scoped tracked source entry malformed')
    required={WORKFLOW,TEST,'ios/App/NotesExpandedPages.swift','ios/Sources/NotesCore/Notes.swift','ios/Tests/NotesCoreTests/PaperNotebookLocalExportTests.swift','tools/paper_iphone_notebook_backup_source_proof.py','tools/paper-iphone-notebook-backup-case.sh','tools/paper_iphone_notebook_backup_observer.py','tools/paper_iphone_notebook_backup_receipt.py','tools/test_paper_iphone_notebook_backup_receipt.py'}
    require(required<=set(files),'Actual backup source/workflow missing');return dict(count=len(files),sha256=digest(bytes_file(root/'source-manifest-before.json')),test=files[TEST])

def original_notebook(before,after):
    require(before==after and bool(before),'Actual original notebook bytes changed')
    b=strict_json(before);notes=actual_notes(b);product=notes.get('00000000-0000-4000-8000-000000000002')
    require(b.get('version')==10 and len(notes)==30 and sum(n.get('archived') is True for n in notes.values())==6 and len(b.get('deletedNotes',[]))==4 and len(b.get('revisions',[]))==4 and {x['id'] for x in b.get('folders',[])}=={'work','personal','journal','ideas','study','travel'},'Actual original D fixture identity/counts differ')
    require(product and product.get('title')=='Product Roadmap' and [x['name'] for x in product.get('attachments',[])]==['Current launch.txt'],'Actual original rich note/attachment absent')
    return dict(originalNotebookSHA256=digest(before),originalNotebookBytes=len(before),notes=30,archived=6,deleted=4,revisions=4,originalBytesIndependentlyUnchanged=True)

def readback_status(kind,observed):
    if kind=='cancel':require(observed=={'receipt':CANCEL},'Actual native cancellation receipt differs');return dict(providerReportedSaved=False,appReadbackVerified=False,independentExternalBytesVerified=False)
    require(set(observed)=={'receipt','appReadbackVerified','providerReportedSaved'} and observed['providerReportedSaved']=='true' and observed['receipt'] in (VERIFIED,UNVERIFIED),'Actual provider result receipt missing or mismatched')
    v=observed['receipt']==VERIFIED;require(observed['appReadbackVerified']==('true' if v else 'false'),'Actual readback status contradicts native receipt')
    return dict(providerReportedSaved=True,appReadbackVerified=v,independentExternalBytesVerified=False)

def stage(d,key):
    stem='diagnostic-paper-notebook-backup-'+key;p=attachment(d,stem,'.png');h=attachment(d,stem+'-hierarchy','.txt');state=attachment(d,stem+'-state','.json');text=raw(h);v=obj(state)
    require(text.startswith('NONCANONICAL actual notebook backup '+key+'\n') and set(v)=={'stage','observed'} and v['stage']==key and isinstance(v['observed'],dict) and all(isinstance(x,str) for x in v['observed'].values()),'Actual native backup stage evidence both missing')
    pids=re.findall(r"(?m)^Attributes: Application, [^\n]*?pid: (\d+), label: 'Grapsee Notes'\s*$",text);require(len(pids)==1 and int(pids[0])>0,'Actual foreground Grapsee native app PID absent')
    window=re.findall(r'(?m)^\s*Window \(Main\),[^\n]*?\{\{([-0-9.]+),\s*([-0-9.]+)\},\s*\{([0-9.]+),\s*([0-9.]+)\}\}\s*$',text);require(len(window)==1 and tuple(map(float,window[0]))==(0.,0.,393.,852.),'Actual unique portrait iPhone viewport absent')
    encoded,exif,display=inspect_png(p);require(exif in (None,1) and encoded==display and abs(display[0]-1179)<=2 and abs(display[1]-2556)<=2,'Actual native portrait PNG differs')
    data=bytes_file(p);return dict(pid=int(pids[0]),pngSHA256=digest(data),hierarchySHA256=digest(bytes_file(h)),stateSHA256=digest(bytes_file(state)),pixels=png_pixels(data,*display,True)),text,v['observed']

def observations(d,guest,pid):
    initial=obj(d/'host-initial.json');require(initial.get('guest')==guest and initial.get('containerAbsent') is True and initial.get('processAbsent') is True and type(initial.get('monotonicNs')) is int,'Actual fresh synthetic app absence not established')
    rows=[strict_json(x.encode()) for x in raw(d/'host-observations.jsonl').splitlines()];final=obj(d/'host-final.json');require(len(rows)>=3 and rows[-1]==final and initial['monotonicNs']<rows[0]['monotonicNs'] and all(a['monotonicNs']<z['monotonicNs'] for a,z in zip(rows,rows[1:])),'Actual continuous read-only observation incomplete')
    before=bytes_file(d/'host-original-notebook.json');after=bytes_file(d/'host-final-notebook.json');result=original_notebook(before,after);h=result['originalNotebookSHA256'];container=same_id(final['container']);first=False;seen=False
    for r in rows:
        require(set(r)=={'guest','container','monotonicNs','pid','processRows','notebookSHA256'} and r['guest']==guest and same_id(r['container'])==container and r['pid'] in (None,pid),'Actual different synthetic app container/process')
        live=[];require(isinstance(r['processRows'],list),'Actual process rows absent')
        for line in r['processRows']:
            m=re.fullmatch(r'(-|\d+)\s+-?\d+\s+(?:UIKitApplication:com[.]grapsee[.]notes\[[^\]]+\](?:\[[^\]]+\])*|application[.]com[.]grapsee[.]notes(?:[.][0-9]+)*)',line.strip());require(m,'Actual unrelated process row')
            if m[1].isdigit():live.append(int(m[1]))
        require((r['pid'] is None and not live) or live==[r['pid']],'Actual native PID evidence invalid')
        if r['notebookSHA256'] is not None:first=True;require(r['notebookSHA256']==h,'Actual notebook changed during native export')
        elif first:raise ValueError('Actual original notebook disappeared during native export')
        if r['pid']==pid and r['notebookSHA256']==h:seen=True
    require(first and seen and final['notebookSHA256']==h and not (d/'host-unexpected-changed-notebook.json').exists() and not (d/'host-unexpected-changed-final-notebook.json').exists(),'Actual exact original raw book observation not established')
    return dict(result,container=container,samples=len(rows))

def case(d,label,kind,build):
    g=fields(d/'guest.txt');require(set(g)=={'udid','theme','device','runtime'} and g['theme']==label and g['device'].endswith('.iPhone-16') and g['runtime'].startswith('com.apple.CoreSimulator.SimRuntime.iOS-'),'Actual guest identity/theme differs');u=g['udid'];same_id(u);require(u!=build['buildDevice'],'Actual build guest reused')
    before=strict_json(bytes_file(d/'guest-before.json'));require(isinstance(before,list) and len(before)==1 and before[0].get('udid')==u and before[0].get('state')=='Booted' and before[0].get('isAvailable') is True,'Actual fresh booted guest missing')
    require(strict_json(bytes_file(d/'guest-after.json'))==[] and raw(d/'preinstall-status.txt').strip().isdigit() and int(raw(d/'preinstall-status.txt').strip())!=0 and raw(d/'preinstall.log').strip(),'Actual preinstall absence or guest teardown missing')
    require(all(raw(d/f'appearance-{k}.txt').strip().lower()==label.lower() for k in ('before','after')) and raw(d/'content-size.txt').strip() and obj(d/'code-before.json')==obj(d/'code-after.json')==build['code'],'Actual guest appearance or built code differs')
    method=METHOD[kind];require(fields(d/'instrument-request.txt')=={'method':method,'theme':label} and native_iphone_pass(d) and re.search(r"(?m)^\s*Test Case '-\[(?:[^ ]+[.])?PaperBatchDJourneyUITests "+method+r"\]' passed ",raw(d/'test.log')),'Actual exact backup native method failed')
    summary=obj(d/'actual-xcresult-summary.json');require(all(type(summary.get(k)) is int and summary[k]==n for k,n in (('totalTestCount',1),('passedTests',1),('failedTests',0),('skippedTests',0))) and summary.get('result')=='Passed' and not summary.get('testFailures') and summary.get('expectedFailures',0)==0,'Actual native backup result failed')
    cfg=summary.get('devicesAndConfigurations');require(isinstance(cfg,list) and len(cfg)==1 and cfg[0].get('device',{}).get('deviceId')==u and cfg[0]['device'].get('modelName')=='iPhone 16' and cfg[0]['device'].get('platform')=='iOS Simulator','Actual native result guest mismatch')
    nodes=list(component('paper-storage-iphone-receipt').case_nodes(obj(d/'actual-xcresult-tests.json')));require(len(nodes)==1 and nodes[0][0].get('result')=='Passed' and any('PaperBatchDJourneyUITests' in x for x in nodes[0][1]) and any(str(nodes[0][0].get(k,'')).removesuffix('()').split('/')[-1].split('.')[-1]==method for k in ('name','nodeIdentifier')),'Actual exact native testcase missing')
    bundle=d/'Native.xcresult';require(bundle.is_dir() and not bundle.is_symlink() and (bundle/'Info.plist').is_file() and (bundle/'Data').is_dir(),'Actual full original XCTest result missing');members={}
    for p in sorted(bundle.rglob('*')):
        require(not p.is_symlink() and (p.is_file() or p.is_dir()),'Unsafe actual result member')
        if p.is_file():
            with p.open('rb') as f:members[str(p.relative_to(bundle))]=hashlib.file_digest(f,'sha256').hexdigest()
    require(len(members)>2 and any(k.startswith('Data/') for k in members),'Actual full native result members absent')
    stages={};facts={};texts={};pids=set()
    for key in STAGES[kind]:
        c,h,x=stage(d,key);stages[key]=c;facts[key]=x;texts[key]=h;pids.add(c['pid'])
    require(len(pids)==1,'Actual same native app process differs');pid=next(iter(pids));observed=observations(d,u,pid)
    if kind=='cancel':
        for key in ('cancel-native-picker','cancel-second-picker'):require('Cancel' in texts[key],'Actual native Files Cancel absent')
        for key in ('cancel-native-receipt','cancel-second-receipt'):require(CANCEL in texts[key],'Actual app cancellation receipt missing');result=readback_status('cancel',facts[key])
        for key in ('cancel-initial','cancel-fresh-reopened'):require('paper-backup-export' in texts[key] and 'paper-backup-receipt' not in texts[key],'Actual fresh Backup owner stale')
    else:
        require(facts['local-provider-choice']=={'provider':'On My iPhone'} and 'On My iPhone' in texts['local-provider-choice'],'Actual affirmative native local provider absent')
        b=facts['local-provider-before-save'];require(set(b)=={'provider','filename'} and b['provider']=='On My iPhone' and b['filename'] in ('Grapsee-notebook','Grapsee-notebook.json') and all(k in texts['local-provider-before-save'] for k in ('On My iPhone','Save',b['filename'])),'Actual native local Save destination/filename differs')
        result=readback_status('local',facts['local-provider-result']);require(facts['local-provider-result']['receipt'] in texts['local-provider-result'] and 'paper-backup-export' in texts['local-provider-fresh-reopen'] and 'paper-backup-receipt' not in texts['local-provider-fresh-reopen'],'Actual provider receipt or fresh Backup owner differs')
    return dict(passed=True,guest=g,original=observed,actualProvider=result,native=stages,fullOriginalXCResultMembers=members)

def seal(root,revision):
    errors=[];cases={}
    try:s=source(root,revision);build=verify_iphone_build(root,revision)
    except Exception as e:s=build=None;errors.append('build: '+str(e))
    for label in ('Light','Dark'):
        for kind in ('cancel','local'):
            key=label+'-'+kind;d=root/'raw'/key
            try:
                require(build is not None,'Actual build unavailable');cases[key]=case(d,label,kind,build)
                if kind=='local' and not cases[key]['actualProvider']['appReadbackVerified']:errors.append(key+': Actual provider reported saved but app could not verify copy.')
            except Exception as e:
                cases[key]=dict(passed=False,error=str(e));errors.append(key+': '+str(e))
                if kind=='local':
                    for limitation in ('local-provider-unavailable','local-provider-collision'):
                        try:c,h,x=stage(d,limitation);require('availability' in x and x['availability'],'Actual limitation detail missing');cases[key]['actualNativeLimitation']=dict(stage=limitation,observation=x,evidence=c)
                        except Exception:continue
    passed=[x for x in cases.values() if x['passed']];guests=[x['guest']['udid'] for x in passed]
    if len(guests)!=len(set(guests)):errors.append('Actual disposable guest reused')
    files={}
    for p in sorted(root.rglob('*')):
        if p.is_symlink():errors.append('Unsafe evidence symlink '+str(p.relative_to(root)))
        elif p.is_file() and p!=root/'receipt.json':
            with p.open('rb') as f:files[str(p.relative_to(root))]=hashlib.file_digest(f,'sha256').hexdigest()
    return dict(format=1,revision=revision,scope='iphone-actual-local-notebook-backup',gatePassed=not errors,noncanonical=True,canonicalCredit=0,physicalDevice=False,independentExternalBytesVerified=False,actualSource=s,build=build,cases=cases,errors=errors,rawFileSHA256=files)
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--evidence',type=Path,required=True);p.add_argument('--revision',required=True);a=p.parse_args();r=seal(a.evidence,a.revision);(a.evidence/'receipt.json').write_text(json.dumps(r,sort_keys=True,indent=2)+'\n');print(json.dumps(dict(gatePassed=r['gatePassed'],errors=r['errors'])));raise SystemExit(0 if r['gatePassed'] else 1)
