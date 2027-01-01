#!/usr/bin/env python3
"""Strict noncanonical native 11.20 preset owner and actual durable GDRAW.
Original XCTest + exact scoped privately observed raw bytes are both required.
No canonical, physical, external-provider or simulated stale-callback claim."""
from pathlib import Path
import argparse,base64,hashlib,json,math,re
from paper_draft_desk_receipt import (require,raw,fields,obj,bytes_file,digest,same_id,actual_notes,attachment,component,verify_iphone_build,HEX)
from paper_d_offline_smoke_receipt import strict_json,png_pixels
from paper_iphone_native_status import native_iphone_pass
from paper_iphone_capture_orientation import inspect_png
WORKFLOW='.github/workflows/paper-iphone-preset-owner-evidence.yml'
METHOD='testPaperDrawingPresetPendingOwnerSafety'
TEST='ios/UITests/PaperDrawingNativeJourneyUITests.swift'
STAGES=['original','dirty-stayed','discard-selected-other','original-after-discard','new-exact-copy','delete-stayed','exact-copy-deleted','header-stayed','canvas-discarded','actual-used','saved-originals-retained','reopened-actual-tool']
PORTRAIT={'canvas-discarded','actual-used','reopened-actual-tool'}
DECISIONS=['Stay','Discard','Stay','Discard','Stay','Discard']
CARD='advanced-preset-card-'
EXPECTED_PATH='tools/fixtures/paper-iphone-preset-owner-expected-profiles.json'
EXPECTED_SOURCES={'ios/Sources/NotesCore/AdvancedBrushModel.swift','ios/Sources/NotesCore/DrawingModel.swift','ios/App/PaperDrawingNativeFixture.swift','tools/paper-iphone-preset-owner-expected-profiles.swift'}
FIXTURE=[('Botanical ink','advanced.paper-studio-pen','ink.fine','#1A8976',5,.9),('Pencil study','advanced.studio-pencil','pencil.graphite','#4A4658',4,1),('Felt lettering','advanced.paper-felt-pen','ink.fine','#6923DA',7,.9),('Dry charcoal','advanced.charcoal-stick','pencil.charcoal','#181434',12,.8)]

def pixels(s):
    m=re.fullmatch(r'([1-9][0-9]*) (?:px|pixels)',s) if isinstance(s,str) else None
    require(m and 1<=int(m[1])<=512,'Actual exact native pixel value invalid');return int(m[1])
def eq(a,b):return json.dumps(a,sort_keys=True,ensure_ascii=False)==json.dumps(b,sort_keys=True,ensure_ascii=False)
def projection(x,exclude):return {k:v for k,v in x.items() if k not in exclude}
def expected_profiles():
    artifact=Path(__file__).resolve().parent/'fixtures'/'paper-iphone-preset-owner-expected-profiles.json'
    v=obj(artifact);require(set(v)=={'format','sourceSHA256','profiles'} and v['format']==1 and set(v['sourceSHA256'])==EXPECTED_SOURCES and all(HEX.fullmatch(x) for x in v['sourceSHA256'].values()),'Actual compiled fixture expected source proof malformed')
    profiles=v['profiles'];require(isinstance(profiles,list) and len(profiles)==4 and [p.get('name') for p in profiles]==[f[0] for f in FIXTURE] and all('id' not in p and len(p.get('settings',{}))>=28 for p in profiles),'Actual complete compiled fixture profiles missing')
    return v

def verify_source(root,revision):
    before=obj(root/'source-manifest-before.json');after=obj(root/'source-manifest-after.json');require(before==after and before.get('revision')==revision,'Actual exact native source changed')
    fs=before.get('files');require(isinstance(fs,dict) and len(fs)>100,'Actual whole tracked iPhone/tool source missing')
    for p,v in fs.items():
        require((p.startswith(('ios/','tools/')) or p==WORKFLOW) and not Path(p).is_absolute() and '..' not in Path(p).parts,'Out-of-scope source entry')
        require(set(v)=={'blob','sha256','bytes','mode'} and re.fullmatch(r'[0-9a-f]{40}',v['blob']) and HEX.fullmatch(v['sha256']) and type(v['bytes']) is int and v['bytes']>=0 and v['mode'] in ('100644','100755'),'Actual tracked source row invalid')
    required={WORKFLOW,TEST,'ios/App/AdvancedPresetsWorkspace.swift','ios/App/AdvancedModernWorkspace.swift','ios/App/AdvancedDrawingWorkspaceView.swift','ios/Sources/NotesCore/AdvancedToolPresets.swift','tools/paper_iphone_preset_owner_source_proof.py','tools/paper-iphone-preset-owner-case.sh','tools/paper_iphone_preset_owner_observer.py','tools/paper_iphone_preset_owner_receipt.py','tools/test_paper_iphone_preset_owner_receipt.py',EXPECTED_PATH}|EXPECTED_SOURCES
    require(required<=set(fs),'Actual exact preset source/runner inventory missing')
    expectation=expected_profiles();project=Path(__file__).resolve().parent.parent
    require(all(fs[x]['sha256']==h and digest(bytes_file(project/x))==h for x,h in expectation['sourceSHA256'].items()) and fs[EXPECTED_PATH]['sha256']==digest(bytes_file(project/EXPECTED_PATH)),'Actual expected-profile core/fixture source or artifact changed; regenerate from the exact current compiled model before using this baseline')
    return dict(count=len(fs),sha256=digest(bytes_file(root/'source-manifest-before.json')),test=fs[TEST],compiledExpectedFixtureSHA256=fs[EXPECTED_PATH]['sha256'])

def stage_capture(d,stem,header,portrait):
    p=attachment(d,stem,'.png');h=attachment(d,stem+'-hierarchy','.txt');text=raw(h)
    require(text.startswith(header+'\n'),'Actual scoped native hierarchy missing')
    pid=re.findall(r"(?m)^Attributes: Application, [^\n]*?pid: (\d+), label: 'Grapsee Notes'\s*$",text)
    require(len(pid)==1 and int(pid[0])>0,'Actual foreground native app PID absent')
    w=re.findall(r'(?m)^\s*Window \(Main\),[^\n]*?\{\{([-0-9.]+),\s*([-0-9.]+)\},\s*\{([0-9.]+),\s*([0-9.]+)\}\}\s*$',text)
    require(len(w)==1,'Actual native main window ambiguous');x,y,width,height=map(float,w[0]);require(abs(x)<=1 and abs(y)<=1 and (width,height)==((393,852) if portrait else (852,393)),'Actual native viewport/orientation differs')
    encoded,orientation,display=inspect_png(p);require(abs(display[0]-3*width)<=2 and abs(display[1]-3*height)<=2 and (display[0]<display[1])==portrait,'Actual original PNG/native viewport mismatch')
    if portrait:require(orientation in (None,1) and encoded==display,'Actual portrait PNG orientation differs')
    pic=bytes_file(p)
    return dict(pid=int(pid[0]),pngSHA256=digest(pic),hierarchySHA256=digest(bytes_file(h)),pixels=png_pixels(pic,*encoded,True),encoded=list(encoded),display=list(display),orientation=orientation),text

def stages(d):
    observations={};captures={};texts={};original=None
    for key in STAGES:
        stem='diagnostic-paper-drawing-preset-owner-'+key
        cap,text=stage_capture(d,stem,'NONCANONICAL actual preset owner '+key,key in PORTRAIT)
        st=obj(attachment(d,stem+'-state','.json'));require(set(st)=={'stage','originalCardIDs','actual'} and st['stage']==key and isinstance(st['actual'],dict) and all(isinstance(v,str) for v in st['actual'].values()),'Actual native stage state malformed')
        ids=st['originalCardIDs'];require(isinstance(ids,list) and len(ids)==4 and len(set(ids))==4 and all(isinstance(i,str) and i.startswith(CARD) and len(i)>len(CARD) for i in ids),'Actual original card owner IDs absent')
        if original is None:original=ids
        require(original==ids,'Actual original native preset IDs changed')
        observations[key]=st['actual'];captures[key]=dict(cap,stateSHA256=digest(bytes_file(attachment(d,stem+'-state','.json'))));texts[key]=text
    x=observations;require(x['original']['size']=='5 px' and x['original']['opacity']=='90%' and 'Studio pen' in x['original']['source'],'Actual initial saved A metadata differs')
    require(pixels(x['dirty-stayed']['size'])!=5 and 'Mechanical Pencil' in x['dirty-stayed']['source'] and x['discard-selected-other']=={'size':'4 px','opacity':'100%'} and x['original-after-discard']=={'size':'5 px','opacity':'90%'},'Actual dirty Stay/Discard or original restoration differs')
    copy=x['new-exact-copy']['copyID'];require(copy.startswith(CARD) and copy not in original and pixels(x['new-exact-copy']['size'])!=5 and x['delete-stayed']['copyID']==copy and pixels(x['delete-stayed']['pendingB'])!=4 and x['exact-copy-deleted']=={'copyID':copy},'Actual exact disposable target/new save or deletion differs')
    require(copy in texts['new-exact-copy'] and copy in texts['delete-stayed'] and copy not in texts['exact-copy-deleted'] and copy not in texts['saved-originals-retained'],'Actual disposable card presence/removal differs')
    for key in ('original','exact-copy-deleted','saved-originals-retained'):require(all(i in texts[key] for i in original),'Actual original cards missing: '+key)
    before=x['header-stayed']['liveBefore'];require(pixels(x['header-stayed']['size'])!=5 and x['canvas-discarded']=={'liveBefore':before,'liveAfter':before},'Actual Canvas discard changed active live tool')
    used=x['actual-used'];require('Mechanical Pencil' in used['source'] and pixels(used['expectedSize'])==pixels(used['liveSize'])!=pixels(before) and used['title'].startswith('Native static preview '),'Actual explicit source/size/title Use differs')
    require(x['saved-originals-retained']=={'copyID':copy,'title':used['title'],'expectedSize':used['expectedSize']} and x['reopened-actual-tool']=={'copyID':copy,'title':used['title'],'liveSize':used['liveSize'],'expectedSize':used['expectedSize']},'Actual saved/reopened current tool differs')
    p1=captures['original']['pid'];p2=captures['saved-originals-retained']['pid'];require(p1!=p2 and all(captures[k]['pid']==(p2 if k in ('saved-originals-retained','reopened-actual-tool') else p1) for k in STAGES),'Actual distinct native app processes not established')
    decisions={}
    for i,choice in enumerate(DECISIONS,1):
        cap,h=stage_capture(d,'diagnostic-paper-drawing-preset-owner-decision-'+str(i),f'NONCANONICAL actual preset decision {i} choose {choice}',False)
        require(cap['pid']==p1 and 'Discard unapplied preset changes?' in h and 'Stay here' in h and 'Discard preview' in h and 'Apply & continue' not in h,'Actual native dirty decision labels differ')
        decisions[str(i)]=cap
    return dict(originalCardIDs=original,copyID=copy,title=used['title'],expectedSize=used['expectedSize'],liveSize=used['liveSize'],firstPID=p1,secondPID=p2,stages=captures,decisions=decisions)

def validate_drawing(doc,original,copy,title,size):
    require(isinstance(doc,dict) and doc.get('title')==title and doc.get('schemaVersion')==2 and 'brush-preset-metadata' in doc.get('paperFeatures',[]),'Actual saved editable drawing schema/title missing')
    same_id(doc.get('id'));brush=doc.get('brush');state=doc.get('advancedBrushState');require(isinstance(brush,dict) and isinstance(state,dict),'Actual durable brush state missing')
    ids=[x.removeprefix(CARD) for x in original];gone=copy.removeprefix(CARD);custom=state.get('custom');require(isinstance(custom,list) and len(custom)==4 and {p.get('id') for p in custom}==set(ids) and gone not in ids and state.get('imported')==[],'Actual original four custom profiles/disposable deletion mismatch')
    profiles={p['id']:p for p in custom};expected=expected_profiles()['profiles']
    for ident,known,(name,source,tool,colour,initial,opacity) in zip(ids,expected,FIXTURE):
        p=profiles[ident];require(p.get('name')==name and p.get('origin')=='custom' and p.get('sourceBrushId')==source and p.get('baseToolId')==tool and p.get('presetColor')==colour and p.get('settings',{}).get('size')==initial and p['settings'].get('opacity')==opacity,'Actual original saved brush changed: '+name)
        require(eq(projection(p,{'id'}),known),'Actual original complete saved profile/settings differ from the exact compiled fixture: '+name)
    draft=state.get('draftSettings');require(state.get('selectedId')==ids[0] and state.get('draftSourceBrushId')=='advanced.mechanical-pencil' and isinstance(draft,dict) and brush.get('toolId')=='pencil.mechanical' and brush.get('color')=='#1A8976','Actual explicit current source/selected brush/ink differs')
    v=draft.get('size');require(type(v) in (int,float) and math.isfinite(v) and .5<=v<=512 and brush.get('size')==v and math.floor(v+.5)==pixels(size) and brush.get('opacity')==draft.get('opacity')==1,'Actual stored brush size/opacity does not match exact native applied readout')
    require(gone not in state.get('recent',[]) and gone not in state.get('favorites',[]),'Actual deleted disposable still referenced')
    return dict(drawingID=doc['id'],storedSize=v,storedOpacity=draft['opacity'],source=state['draftSourceBrushId'],originalIDs=ids,deletedCopyID=gone)

def validate_books(initial,final,native):
    old=actual_notes(initial);new=actual_notes(final)
    require(len(old)==1 and len(new)==2 and set(old)<set(new) and all(eq(new[k],n) for k,n in old.items()),'Actual original synthetic notebook note was changed or extra note created')
    base=next(iter(old.values()));require(base.get('title')=='Native drawing test notebook' and base.get('body')=='Disposable local creative workspace test.' and base.get('attachments')==[],'Wrong actual starting drawing fixture')
    require(eq(projection(initial,{'version','notes'}),projection(final,{'version','notes'})),'Actual unrelated notebook metadata changed')
    note=next(new[k] for k in new if k not in old);require(note.get('title')==native['title'] and len(note.get('attachments',[]))==1,'Actual new saved drawing note/title attachment differs')
    a=note['attachments'][0];require(a.get('sourceKind')=='drawing' and a.get('name')==native['title']+'.gdraw' and isinstance(a.get('data'),str),'Actual editable drawing attachment missing')
    wire=base64.b64decode(a['data'],validate=True);require(base64.b64encode(wire).decode()==a['data'] and 0<len(wire)<=8*1024*1024,'Actual editable GDRAW bytes malformed')
    doc=strict_json(wire);same_id(doc.get('id'),a.get('id'));same_id(note['id'],doc['id'])
    out=validate_drawing(doc,native['originalCardIDs'],native['copyID'],native['title'],native['expectedSize']);return dict(out,attachmentSHA256=digest(wire),noteID=note['id'])

def observe(d,g,native):
    initial=obj(d/'host-initial.json');require(initial.get('guest')==g and initial.get('containerAbsent') is True and initial.get('processAbsent') is True and type(initial.get('monotonicNs')) is int,'Actual fresh observer absence missing')
    rows=[strict_json(x.encode()) for x in raw(d/'host-observations.jsonl').splitlines()];final=obj(d/'host-final.json');require(len(rows)>=3 and rows[-1]==final and initial['monotonicNs']<rows[0]['monotonicNs'] and all(a['monotonicNs']<z['monotonicNs'] for a,z in zip(rows,rows[1:])),'Actual independent process observations incomplete')
    known={};container=same_id(rows[0]['container']);seen=set()
    for r in rows:
        require(set(r)=={'guest','container','monotonicNs','pid','processRows','notebookSHA256'} and r['guest']==g and same_id(r['container'])==container,'Actual same disposable container differs')
        pid=r['pid'];live=[];require(isinstance(r['processRows'],list),'Actual native process rows missing')
        for line in r['processRows']:
            m=re.fullmatch(r'(-|\d+)\s+-?\d+\s+(?:UIKitApplication:com[.]grapsee[.]notes\[[^\]]+\](?:\[[^\]]+\])*|application[.]com[.]grapsee[.]notes(?:[.][0-9]+)*)',line.strip());require(m,'Actual unrelated native process row')
            if m[1].isdigit():live.append(int(m[1]))
        require((pid is None and not live) or type(pid) is int and live==[pid] and pid>0,'Actual observed app PID differs')
        if pid:seen.add(pid)
        h=r['notebookSHA256'];require(h is None or isinstance(h,str) and HEX.fullmatch(h),'Malformed actual scoped raw hash')
        if h and h not in known:
            b=bytes_file(d/f'host-notebook-{h}.json');require(digest(b)==h,'Actual scoped raw hash mismatch');known[h]=b
    require(seen=={native['firstPID'],native['secondPID']} and set(obj(d/'host-observation-manifest.json'))==set(known) and obj(d/'host-observation-manifest.json')=={h:len(v) for h,v in known.items()},'Actual two-process/raw inventory mismatch')
    first=next((i for i,r in enumerate(rows) if r['notebookSHA256']),-1);require(first>=0 and all(r['notebookSHA256'] for r in rows[first:]),'Actual synthetic durable notebook vanished')
    old=known[rows[first]['notebookSHA256']];end=known[final['notebookSHA256']];proof=validate_books(strict_json(old),strict_json(end),native)
    new=actual_notes(strict_json(end));base=actual_notes(strict_json(old));seen_saved=False
    for r in rows[first:]:
        b=strict_json(known[r['notebookSHA256']]);ns=actual_notes(b)
        require(set(ns) in (set(base),set(new)),'Actual unexpected intermediate notebook membership')
        if set(ns)==set(base):require(not seen_saved and eq(b,strict_json(old)),'Actual original notebook changed before durable Save')
        else:
            seen_saved=True;validate_books(strict_json(old),b,native)
            require(all(eq(projection(ns[k],{'viewedAt'}),projection(v,{'viewedAt'})) for k,v in new.items()),'Actual saved editable drawing changed after commit/reopen')
    require(seen_saved and any(r['pid']==native['secondPID'] and r['notebookSHA256'] for r in rows),'Actual new process durable observation missing')
    return dict(proof,container=container,initialNotebookSHA256=digest(old),finalNotebookSHA256=digest(end),samples=len(rows))

def case(d,label,build):
    g=fields(d/'guest.txt');require(set(g)=={'udid','device','runtime','theme'} and g['theme']==label and g['device'].endswith('.iPhone-16') and g['runtime'].startswith('com.apple.CoreSimulator.SimRuntime.iOS-'),'Actual fresh native guest differs');udid=g['udid'];same_id(udid);require(udid!=build['buildDevice'],'Actual build guest reused')
    before=strict_json(bytes_file(d/'guest-before.json'));require(isinstance(before,list) and len(before)==1 and before[0].get('udid')==udid and before[0].get('state')=='Booted' and before[0].get('isAvailable') is True,'Actual fresh guest not booted')
    require(strict_json(bytes_file(d/'guest-after.json'))==[] and raw(d/'preinstall-status.txt').strip().isdigit() and int(raw(d/'preinstall-status.txt').strip())!=0 and raw(d/'preinstall.log').strip(),'Actual fresh/teardown scope missing')
    require(all(raw(d/f'appearance-{p}.txt').strip().lower()==label.lower() for p in ('before','after')) and raw(d/'content-size.txt').strip() and obj(d/'code-before.json')==obj(d/'code-after.json')==build['code'],'Actual theme or immutable code differs')
    require(fields(d/'instrument-request.txt')=={'method':METHOD,'theme':label} and native_iphone_pass(d) and re.search(r"(?m)^\s*Test Case '-\[(?:[^ ]+[.])?PaperDrawingNativeJourneyUITests "+METHOD+r"\]' passed ",raw(d/'test.log')),'Actual exact native method failed')
    summary=obj(d/'actual-xcresult-summary.json');require(all(type(summary.get(k)) is int and summary[k]==n for k,n in (('totalTestCount',1),('passedTests',1),('failedTests',0),('skippedTests',0))) and summary.get('result')=='Passed' and not summary.get('testFailures') and summary.get('expectedFailures',0)==0,'Actual single native result mismatch')
    configs=summary.get('devicesAndConfigurations');require(isinstance(configs,list) and len(configs)==1 and configs[0].get('device',{}).get('deviceId')==udid and configs[0]['device'].get('modelName')=='iPhone 16' and configs[0]['device'].get('platform')=='iOS Simulator','Actual native result guest mismatch')
    cases=list(component('paper-storage-iphone-receipt').case_nodes(obj(d/'actual-xcresult-tests.json')));require(len(cases)==1 and cases[0][0].get('result')=='Passed' and any('PaperDrawingNativeJourneyUITests' in x for x in cases[0][1]) and any(str(cases[0][0].get(k,'')).removesuffix('()').split('/')[-1].split('.')[-1]==METHOD for k in ('name','nodeIdentifier')),'Actual exact native testcase missing')
    bundle=d/'Native.xcresult';require(bundle.is_dir() and not bundle.is_symlink() and (bundle/'Info.plist').is_file() and (bundle/'Data').is_dir(),'Actual full original native result absent');members={}
    for p in sorted(bundle.rglob('*')):
        require(not p.is_symlink() and (p.is_file() or p.is_dir()),'Unsafe original result member')
        if p.is_file():
            with p.open('rb') as stream:members[str(p.relative_to(bundle))]=hashlib.file_digest(stream,'sha256').hexdigest()
    require(len(members)>2 and any(x.startswith('Data/') for x in members),'Actual full original native result incomplete')
    native=stages(d);durable=observe(d,udid,native);return dict(passed=True,guest=g,native=native,actualDurable=durable,originalXCResultMembers=members)

def seal(root,revision):
    errors=[];cases={}
    try:source=verify_source(root,revision);build=verify_iphone_build(root,revision)
    except Exception as e:source=build=None;errors.append('build: '+str(e))
    for label in ('Light','Dark'):
        try:require(build is not None,'Actual build unavailable');cases[label]=case(root/'raw'/label,label,build)
        except Exception as e:cases[label]=dict(passed=False,error=str(e));errors.append(label+': '+str(e))
    passed=[x for x in cases.values() if x['passed']];guests=[x['guest']['udid'] for x in passed];drawings=[same_id(x['actualDurable']['drawingID']) for x in passed]
    if len(guests)!=len(set(guests)) or len(drawings)!=len(set(drawings)):errors.append('Actual independent disposable guest/drawing reused')
    files={}
    for p in sorted(root.rglob('*')):
        if p.is_symlink():errors.append('Unsafe evidence symlink '+str(p.relative_to(root)))
        elif p.is_file() and p!=root/'receipt.json':
            with p.open('rb') as stream:files[str(p.relative_to(root))]=hashlib.file_digest(stream,'sha256').hexdigest()
    return dict(format=1,revision=revision,scope='iphone-actual-preset-pending-owner',gatePassed=not errors,noncanonical=True,canonicalCredit=0,physicalDevice=False,actualSource=source,build=build,cases=cases,errors=errors,rawFileSHA256=files)
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--evidence',type=Path,required=True);p.add_argument('--revision',required=True);a=p.parse_args();r=seal(a.evidence,a.revision);(a.evidence/'receipt.json').write_text(json.dumps(r,sort_keys=True,indent=2)+'\n');print(json.dumps(dict(gatePassed=r['gatePassed'],errors=r['errors'])));raise SystemExit(0 if r['gatePassed'] else 1)
