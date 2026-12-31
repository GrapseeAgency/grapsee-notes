#!/usr/bin/env python3
"""Strict separate actual typed preferences and attachment Copy proof.
Synthetic unit tests validate this parser, not Android/provider behavior."""
from pathlib import Path
import argparse, hashlib, json, re
from urllib.parse import urlsplit, unquote
from xml.etree import ElementTree as ET
import paper_android_active_journal_receipt as J
from paper_d_offline_smoke_receipt import strict_json
D=J.D
require,raw,fields,obj,b,digest=J.require,J.raw,J.fields,J.obj,J.bytes_file,J.digest
PKG='com.grapsee.notes'
CLASSES={'settings':'PaperStoredPreferencesNativeTest','attachment':'PaperAttachmentCopyIntegrityNativeTest'}
CASES={'settings':('Light',PKG+'.'+CLASSES['settings']+'#testActualWrongTypePrivatePreferencesDoNotPreventNotesOpening'),'attachment':('Light',PKG+'.'+CLASSES['attachment']+'#testActualPrivateSourceToAuthorizedMediaStoreDestinationWithTruncationAndExactReadback')}
WORKFLOW='.github/workflows/paper-android-data-safety-evidence.yml'
APPEARANCE={'style':('string','paper'),'mode':('string','light'),'paper-text-size':('string','malformed'),'paper-grid':('int',42),'paper-covers':('boolean',False),'paper-illustrations':('string','malformed'),'paper-direct-formatting':('long',5),'paper-ocr-language':('string','unknown')}
PROFILE={'display-name':('int',44)}
MODEL=dict(readable=True,displayName='',textSize=1,defaultGrid=False,showCovers=False,showIllustrations=True,editorFormatting=True,ocrLanguage='eng+ben')
SETTINGS_FIELDS={'schemaVersion','sdk','hardware','pid','initialNotebookExists','appearanceBefore','profileBefore','appearanceInjected','profileInjected','appearanceObserved','profileObserved','appearanceRestored','profileRestored','homeDisplayed','homeEnabled','model','observationStartUptimeMillis','observedDurationMillis','observationCount','notebookAfterLaunchExists','notebookAfterCleanupExists','fullMapsRestored'}
ATTACH_FIELDS={'schemaVersion','sdk','hardware','pid','syntheticToken','sourceUri','destinationUri','copyVerified','sourceSHA256','directAliasRejected','privateUri','privateDestinationRejected','mappedUri','mappedAlias','files','cleanup'}
CLEANUP={'stagedDeleted','privateDeleted','sourceDeletedAndAbsent','destinationDeletedAndAbsent'}
EXPECTED_FILES={k:bytes((i*37)%256 for i in range(319)) for k in ('source-before.bin','staged-before.bin','source-after.bin','destination-after.bin','staged-after.bin')}
EXPECTED_FILES.update({'destination-before.bin':bytes([8])*900,'private-before.bin':bytes([7,8,9,10]),'private-after.bin':bytes([7,8,9,10])})

def equal(a,b):return json.dumps(a,sort_keys=True,ensure_ascii=False)==json.dumps(b,sort_keys=True,ensure_ascii=False)
def projected(values,schema):return {k:dict(present=True,type=values[k][0],value=values[k][1]) if k in values else dict(present=False) for k in schema}
def verify_source(root,revision):
    before=obj(root/'source-manifest-before.json');after=obj(root/'source-manifest-after.json')
    require(before==after and before.get('revision')==revision and before.get('platform')=='android','Actual source changed through compilation')
    files=before.get('files');require(isinstance(files,dict) and len(files)>100,'Actual Android source inventory absent')
    for path,row in files.items():
        require((path.startswith(('android/','tools/')) or path==WORKFLOW) and not Path(path).is_absolute() and '..' not in Path(path).parts,'Actual source inventory scope invalid')
        require(set(row)=={'blob','sha256','bytes','mode'} and re.fullmatch(r'[0-9a-f]{40}',row['blob']) and J.HEX.fullmatch(row['sha256']) and type(row['bytes']) is int and row['bytes']>=0 and row['mode'] in ('100644','100755'),'Invalid actual source row')
    required={WORKFLOW,'tools/paper_android_data_safety_receipt.py','tools/paper_android_data_safety_observer.py','tools/paper-android-data-safety-case.sh','tools/paper_android_data_safety_source_proof.py','tools/test_paper_android_data_safety_receipt.py','tools/paper_android_active_journal_observer.py','android/app/src/main/java/com/grapsee/notes/NotesActivity.kt','android/app/src/main/java/com/grapsee/notes/PaperMediaPages.kt'}|{'android/app/src/androidTest/java/com/grapsee/notes/'+x+'.kt' for x in CLASSES.values()}
    require(required<=set(files),'Actual typed/attachment/source/observer/receipt/workflow absent')
    return dict(count=len(files),sha256=digest(b(root/'source-manifest-before.json')),nativeTests={k:files['android/app/src/androidTest/java/com/grapsee/notes/'+v+'.kt'] for k,v in CLASSES.items()})

def native_json(d,keys):
    data=b(d/'receipt.json');v=strict_json(data)
    require(isinstance(v,dict) and set(v)==keys and type(v['schemaVersion']) is int and v['schemaVersion']==1 and type(v['sdk']) is int and v['sdk']==35 and v['hardware'] in ('ranchu','goldfish') and type(v['pid']) is int and v['pid']>0,'Actual exact API35 synthetic receipt missing/invalid')
    return v,digest(data)

def settings_receipt(d):
    v,h=native_json(d,SETTINGS_FIELDS)
    for k in ('initialNotebookExists','notebookAfterLaunchExists','notebookAfterCleanupExists'):require(v[k] is False,'Actual settings unexpectedly created notebook')
    for k in ('homeDisplayed','homeEnabled','fullMapsRestored'):require(v[k] is True,'Actual native Home or exact restored preference proof absent')
    require(equal(v['model'],MODEL),'Actual native model defaults or valid preserved setting differs')
    require(type(v['observationStartUptimeMillis']) is int and v['observationStartUptimeMillis']>0 and type(v['observedDurationMillis']) is int and v['observedDurationMillis']>=6000 and type(v['observationCount']) is int and v['observationCount']>=2,'Actual native repeated live observation missing')
    app=v['appearanceBefore'];prof=v['profileBefore']
    require(isinstance(app,dict) and set(app)==set(APPEARANCE) and equal(prof,projected({},PROFILE)),'Actual initial synthetic known preference projection differs')
    allowed={'style':('paper','legacy'),'mode':('system','light','dark')}
    for k,row in app.items():
        require(equal(row,dict(present=False)) or k in allowed and isinstance(row,dict) and row.get('value') in allowed[k] and equal(row,dict(present=True,type='string',value=row['value'])),'Actual initial known preferences not fresh/safe')
    for label,schema in (('appearance',APPEARANCE),('profile',PROFILE)):
        want=projected(schema,schema)
        require(equal(v[label+'Injected'],want) and equal(v[label+'Observed'],want),'Actual injected/observed raw typed preference differs: '+label)
        require(equal(v[label+'Restored'],v[label+'Before']),'Actual restored known projection differs: '+label)
    tag='PaperSettingsIntegrity';prefix=f'I/{tag}('
    lines=[x for x in raw(d/'native-logcat.txt').splitlines() if x.startswith(prefix)]
    require(len(lines)==2,'Actual independent settings log marker cardinality differs')
    start=re.fullmatch(r'I/PaperSettingsIntegrity\(\s*(\d+)\): actual-observing pid=(\d+) uptime=(\d+)',lines[0])
    final=re.fullmatch(r'I/PaperSettingsIntegrity\(\s*(\d+)\): actual-sdk=35 native-home\+defaults\+valid-preserved\+raw-prefs\+notebook-unchanged=PASS receiptSHA256=([0-9a-f]{64})',lines[1])
    require(start and final and int(start[1])==int(start[2])==int(final[1])==v['pid'] and int(start[3])==v['observationStartUptimeMillis'] and final[2]==h,'Actual same native process/receipt hash not proven')
    return v,h

def preference_xml(data,schema):
    if data is None:return projected({},schema)
    require(len(data)<=1024*1024 and b'<!' not in data,'Unsafe actual scoped preference XML')
    node=ET.fromstring(data)
    require(node.tag=='map' and not node.attrib and not (node.text or '').strip(),'Actual preference XML map invalid')
    out={}
    for child in node:
        key=child.get('name');kind=child.tag
        require(key in schema and key not in out and not list(child) and not (child.tail or '').strip(),'Unexpected/duplicate private preference XML key')
        if kind=='string':
            require(set(child.attrib)=={'name'},'Invalid native string pref representation');value=child.text or ''
        else:
            require(set(child.attrib)=={'name','value'} and not (child.text or '').strip(),'Invalid native typed pref representation');value=child.get('value')
            if kind=='boolean':require(value in ('true','false'),'Invalid actual bool preference');value=value=='true'
            elif kind in ('int','long'):
                require(re.fullmatch(r'-?\d+',value),'Invalid actual integer preference');value=int(value)
            else:raise ValueError('Unexpected native preference XML type')
        out[key]=(kind,value)
    return projected(out,schema)

def host_row(x,guest,case,observed=False):
    wanted={'guest','bootId','monotonicNs','pid','processRows','private'}|({'observingMarker'} if observed else set())
    require(isinstance(x,dict) and set(x)==wanted and x['guest']==guest['serial'] and x['bootId']==guest['bootId'] and type(x['monotonicNs']) is int and x['monotonicNs']>0,'Actual same guest independent sample invalid')
    pid=x['pid'];rows=x['processRows'];require(pid is None and rows==[] or type(pid) is int and pid>0 and isinstance(rows,list) and len(rows)==1 and re.fullmatch(str(pid)+r'\s+'+re.escape(PKG),rows[0]),'Actual exact private package PID missing')
    keys={'notebook','appearance','profile'} if case=='settings' else {'notebook'}
    require(set(x['private'])==keys and x['private']['notebook'] is None and all(h is None or isinstance(h,str) and J.HEX.fullmatch(h) for h in x['private'].values()),'Actual scoped hashes invalid or notebook mutated')
    if observed and x['observingMarker'] is not None:
        marker=x['observingMarker'];require(isinstance(marker,dict) and set(marker)=={'pid','uptime'} and type(marker['pid']) is int and marker['pid']==pid and type(marker['uptime']) is int and marker['uptime']>0,'Actual native observation marker invalid')
    return x

def point_xml(d,row,point,key,schema):
    h=row['private'][key];path=d/f'host-{point}-{key}.xml'
    if h is None:require(not path.exists(),'Unexpected actual XML on absent private field');data=None
    else:data=b(path);require(digest(data)==h,'Actual private XML hash mismatch')
    return preference_xml(data,schema)

def prove_host(d,case,v):
    guest=fields(d/'preflight.txt');before=host_row(obj(d/'host-before.json'),guest,case);after=host_row(obj(d/'host-after.json'),guest,case)
    require(before['pid'] is None and all(h is None for h in before['private'].values()) and after['pid'] in (None,v['pid']) and before['monotonicNs']<after['monotonicNs'],'Actual fresh and final independent no-notebook state differs')
    if case=='attachment':
        require(not list(d.glob('host-*.xml')) and not (d/'host-observations.jsonl').exists(),'Unrequested private preference observations in attachment scope')
        return dict(actualNotebookAbsentBeforeAfter=True,privatePrefsRead=False)
    for key,schema in (('appearance',APPEARANCE),('profile',PROFILE)):
        require(equal(point_xml(d,before,'before',key,schema),projected({},schema)) and equal(point_xml(d,after,'after',key,schema),v[key+'Restored']),'Actual raw preference restore differs: '+key)
    rows=[host_row(strict_json(line.encode()),guest,case,True) for line in raw(d/'host-observations.jsonl').splitlines()]
    require(rows and before['monotonicNs']<rows[0]['monotonicNs']<=rows[-1]['monotonicNs']<after['monotonicNs'] and all(a['monotonicNs']<b['monotonicNs'] for a,b in zip(rows,rows[1:])) and all(x['pid'] in (None,v['pid']) for x in rows),'Actual same-process observation sequence absent')
    found={};complete=0;marked=0
    for row in rows:
        matches=[]
        for key,schema in (('appearance',APPEARANCE),('profile',PROFILE)):
            h=row['private'][key];data=None
            if h is not None:
                name=f'host-observed-{key}-{h}.xml';data=b(d/name);require(digest(data)==h,'Actual independently retained preference XML differs');found[key+':'+h]=len(data)
            value=preference_xml(data,schema)
            # Two actual independent committed files can change at different moments.
            require(any(equal(value,x) for x in (projected({},schema),v[key+'Before'],v[key+'Injected'])),'Unexpected observed private preference state')
            matches.append(equal(value,v[key+'Injected']))
        if all(matches) and row['pid']==v['pid']:
            complete+=1
            if row['observingMarker']==dict(pid=v['pid'],uptime=v['observationStartUptimeMillis']):marked+=1
    require(complete>0 and marked>0,'Actual same-process independent full malformed raw sample during native live observation absent')
    require(equal(obj(d/'host-observed-inventory.json'),found) and {x.name for x in d.glob('host-observed-*.xml')}=={f'host-observed-{k}-{h}.xml' for k,h in (x.split(':') for x in found)},'Actual independent raw preference file inventory differs')
    return dict(actualNotebookAbsentBeforeAfter=True,privatePrefsRead=True,samples=len(rows),completeInjectedSamples=complete,actualLiveMarkedSamples=marked,retained=found)

def uri(value,authority):
    require(isinstance(value,str) and len(value)<2048,'Actual URI malformed');v=urlsplit(value)
    require(v.scheme=='content' and v.netloc==authority and v.path.startswith('/') and not v.query and not v.fragment and '..' not in unquote(v.path).split('/'),'Wrong actual synthetic provider URI');return v

def attachment_receipt(d):
    v,h=native_json(d,ATTACH_FIELDS);J.same_id(v['syntheticToken'])
    for key in ('copyVerified','directAliasRejected','privateDestinationRejected'):require(v[key] is True,'Actual provider Copy/alias assertion missing')
    require(set(v['cleanup'])==CLEANUP and all(x is True for x in v['cleanup'].values()),'Actual synthetic target cleanup absent')
    a=uri(v['sourceUri'],'media');z=uri(v['destinationUri'],'media');private=uri(v['privateUri'],PKG+'.editorfiles')
    require(a.path!=z.path and all(re.fullmatch(r'/[^/]+/downloads/[1-9]\d*',x.path) for x in (a,z)) and re.fullmatch(r'/editor_media/paper-copy-private-'+re.escape(v['syntheticToken'])+r'[^/]+\.bin',unquote(private.path)),'Actual separate owned Downloads/private target identity differs')
    expected=dict(EXPECTED_FILES);mapped=v['mappedAlias'];require(mapped in ('PASS','UNAVAILABLE'),'Actual mapped alias status invalid')
    if mapped=='PASS':
        require(isinstance(v['mappedUri'],str),'Actual mapped alias URI missing');m=urlsplit(v['mappedUri']);require(m.scheme=='content' and m.netloc in ('com.android.providers.media.documents','com.android.externalstorage.documents','com.android.providers.downloads.documents') and v['mappedUri']!=v['sourceUri'],'Actual mapped provider alias identity invalid');expected['mapped-alias.bin']=expected['source-before.bin']
    elif v['mappedUri'] is not None:require(isinstance(v['mappedUri'],str) and v['mappedUri'].startswith('content://'),'Actual optional unavailable alias URI malformed')
    require(isinstance(v['files'],dict) and set(v['files'])==set(expected) and {x.name for x in d.glob('*.bin')}==set(expected),'Actual separate provider file evidence inventory differs')
    for name,want in expected.items():
        data=b(d/name);require(data==want and equal(v['files'][name],dict(byteCount=len(data),sha256=digest(data))),'Actual exact synthetic provider bytes/hash differ: '+name)
    require(v['sourceSHA256']==digest(expected['source-before.bin']),'Actual source digest differs')
    lines=[x for x in raw(d/'native-logcat.txt').splitlines() if x.startswith('I/PaperAttachmentCopyIntegrity(')]
    require(len(lines)==1,'Actual unique Copy native marker absent')
    m=re.fullmatch(r'I/PaperAttachmentCopyIntegrity\(\s*(\d+)\): sdk=35 real-provider-truncated\+readback\+source\+direct-alias\+private-destination\+cleanup=PASS mapped-alias=(PASS|UNAVAILABLE) receiptSHA256=([0-9a-f]{64})',lines[0])
    require(m and int(m[1])==v['pid'] and m[2]==mapped and m[3]==h,'Actual Copy native receipt hash/PID mismatch')
    return v,h

def stage(d,label,_):
    require(raw(d/'runner-status.txt').strip()==raw(d/'native-log-status.txt').strip()=='0' and raw(d/'preflight-attempt.txt').strip()=='1','Actual one disposable native/observer journey did not complete')
    v,h=(settings_receipt if label=='settings' else attachment_receipt)(d);host=prove_host(d,label,v)
    result=dict(receiptSHA256=h,process=v['pid'],host=host)
    if label=='settings':result.update(actualNativeHome=True,actualObservedDurationMillis=v['observedDurationMillis'],actualRawMapsRestored=True)
    else:result.update(actualVerifiedCopy=True,actualExactTruncation=True,actualSourcePreserved=True,actualMappedAlias=v['mappedAlias'],actualSyntheticCleanup=True,actualSystemPickerSelection=False)
    return result

def seal(root,revision):
    errors=[];cases={}
    try:source=verify_source(root,revision);build=D.android_integrity.verify_build(root,revision)
    except Exception as e:source=build=None;errors.append('build: '+str(e))
    for label in CASES:
        try:
            require(build is not None,'Actual exact host/build proof unavailable')
            cases[label]=D.android_integrity.verify_case(root/'raw'/label,label,cases=CASES,avd_prefix='paper-android-data-safety',stage_verifier=stage)
        except Exception as e:cases[label]=dict(passed=False,error=str(e));errors.append(label+': '+str(e))
    boots=[x['guest']['bootId'] for x in cases.values() if x['passed']]
    if len(boots)!=len(set(boots)):errors.append('Actual fresh disposable guest boot reused')
    files={}
    for p in sorted(root.rglob('*')):
        if p.is_symlink():errors.append('Unsafe evidence symlink: '+str(p.relative_to(root)))
        elif p.is_file() and p!=root/'receipt.json':
            with p.open('rb') as stream:files[str(p.relative_to(root))]=hashlib.file_digest(stream,'sha256').hexdigest()
    return dict(format=1,revision=revision,platform='android',scope='actual-typed-settings-and-verified-attachment-copy',gatePassed=not errors,noncanonical=True,canonicalCredit=0,physicalDevice=False,actualSystemPickerSelection=False,hostBuild=build,actualSource=source,cases=cases,errors=errors,rawFileSHA256=files)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--evidence',required=True,type=Path);p.add_argument('--revision',required=True);a=p.parse_args();r=seal(a.evidence,a.revision)
    (a.evidence/'receipt.json').write_text(json.dumps(r,sort_keys=True,indent=2)+'\n');print(json.dumps(dict(gatePassed=r['gatePassed'],errors=r['errors'])));raise SystemExit(0 if r['gatePassed'] else 1)
