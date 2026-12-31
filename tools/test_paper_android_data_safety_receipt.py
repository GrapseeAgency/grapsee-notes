"""Synthetic-only tests for strict typed-settings and actual Copy receipt verifier."""
from pathlib import Path
import tempfile,unittest,json
import paper_android_data_safety_receipt as R
from xml.etree import ElementTree as ET

def encode(x):return json.dumps(x,sort_keys=True).encode()
def xml(values):
    n=ET.Element('map')
    for key,(kind,value) in values.items():
        child=ET.SubElement(n,kind,name=key)
        if kind=='string':child.text=value
        else:child.set('value',str(value).lower() if kind=='boolean' else str(value))
    return ET.tostring(n,encoding='utf-8')
BOOT='00000000-0000-4000-8000-000000000001';TOKEN='00000000-0000-4000-8000-000000000002';PID=104
class DataSafetyTests(unittest.TestCase):
    def setUp(self):self.tmp=tempfile.TemporaryDirectory();self.d=Path(self.tmp.name)
    def tearDown(self):self.tmp.cleanup()
    def write(self,name,v):p=self.d/name;p.write_bytes(encode(v));return p
    def row(self,t,pid,keys,marker=False):
        x=dict(guest='emulator-5556',bootId=BOOT,monotonicNs=t,pid=pid,processRows=[] if pid is None else [str(pid)+' '+R.PKG],private=keys)
        if marker:x['observingMarker']=dict(pid=PID,uptime=1000)
        return x
    def settings(self):
        a,p=R.projected({},R.APPEARANCE),R.projected({},R.PROFILE);inj=R.projected(R.APPEARANCE,R.APPEARANCE);prof=R.projected(R.PROFILE,R.PROFILE)
        self.v=dict(schemaVersion=1,sdk=35,hardware='ranchu',pid=PID,initialNotebookExists=False,appearanceBefore=a,profileBefore=p,appearanceInjected=inj,profileInjected=prof,appearanceObserved=inj,profileObserved=prof,appearanceRestored=a,profileRestored=p,homeDisplayed=True,homeEnabled=True,model=R.MODEL,observationStartUptimeMillis=1000,observedDurationMillis=6100,observationCount=3,notebookAfterLaunchExists=False,notebookAfterCleanupExists=False,fullMapsRestored=True)
        self.settings_native()
        (self.d/'preflight.txt').write_text('serial=emulator-5556\nbootId='+BOOT+'\n')
        self.write('host-before.json',self.row(1,None,dict(notebook=None,appearance=None,profile=None)))
        # Actual OS can retain empty map file after preference key restoration.
        empty=xml({});h=R.digest(empty);(self.d/'host-after-appearance.xml').write_bytes(empty)
        self.write('host-after.json',self.row(5,None,dict(notebook=None,appearance=h,profile=None)))
        inventory={};hashes={}
        for k,schema in [('appearance',R.APPEARANCE),('profile',R.PROFILE)]:
            b=xml(schema);h=R.digest(b);hashes[k]=h;inventory[k+':'+h]=len(b);(self.d/f'host-observed-{k}-{h}.xml').write_bytes(b)
        self.write('host-observed-inventory.json',inventory)
        self.rows=[self.row(2,PID,dict(notebook=None,appearance=hashes['appearance'],profile=None)),self.row(3,PID,dict(notebook=None,**hashes),True)]
        self.rows[0]['observingMarker']=None;self.rows_write()
    def rows_write(self):(self.d/'host-observations.jsonl').write_bytes(b'\n'.join(map(encode,self.rows))+b'\n')
    def settings_native(self):
        h=R.digest(self.write('receipt.json',self.v).read_bytes());(self.d/'native-logcat.txt').write_text(f'I/PaperSettingsIntegrity( {PID}): actual-observing pid={PID} uptime=1000\nI/PaperSettingsIntegrity( {PID}): actual-sdk=35 native-home+defaults+valid-preserved+raw-prefs+notebook-unchanged=PASS receiptSHA256={h}\n')
    def attachment(self,mapped='UNAVAILABLE'):
        f=dict(R.EXPECTED_FILES);muri=None
        if mapped=='PASS':f['mapped-alias.bin']=f['source-before.bin'];muri='content://com.android.providers.media.documents/document/image%3A1'
        files={}
        for k,b in f.items():
            (self.d/k).write_bytes(b);files[k]=dict(byteCount=len(b),sha256=R.digest(b))
        self.v=dict(schemaVersion=1,sdk=35,hardware='goldfish',pid=PID,syntheticToken=TOKEN,sourceUri='content://media/external/downloads/1',destinationUri='content://media/external/downloads/2',copyVerified=True,sourceSHA256=R.digest(f['source-before.bin']),directAliasRejected=True,privateUri='content://com.grapsee.notes.editorfiles/editor_media/paper-copy-private-'+TOKEN+'123.bin',privateDestinationRejected=True,mappedUri=muri,mappedAlias=mapped,files=files,cleanup={k:True for k in R.CLEANUP});self.copy_native()
    def copy_native(self):
        h=R.digest(self.write('receipt.json',self.v).read_bytes());(self.d/'native-logcat.txt').write_text(f'I/PaperAttachmentCopyIntegrity( {PID}): sdk=35 real-provider-truncated+readback+source+direct-alias+private-destination+cleanup=PASS mapped-alias={self.v["mappedAlias"]} receiptSHA256={h}\n')
    def test_exact_settings_and_live_independent_raw_xml(self):
        self.settings();v,h=R.settings_receipt(self.d);self.assertEqual(v['model'],R.MODEL);self.assertEqual(R.prove_host(self.d,'settings',v)['actualLiveMarkedSamples'],1)
    def test_settings_wrong_type_or_model_or_native_observation_fails(self):
        self.settings();self.v['appearanceInjected']=dict(self.v['appearanceInjected'],**{'paper-grid':dict(present=True,type='boolean',value=True)});self.settings_native()
        with self.assertRaisesRegex(ValueError,'typed preference differs'):R.settings_receipt(self.d)
        self.settings();self.v['model']=dict(R.MODEL,showCovers=True);self.settings_native()
        with self.assertRaisesRegex(ValueError,'model defaults'):R.settings_receipt(self.d)
        self.settings();self.v['observedDurationMillis']=5999;self.settings_native()
        with self.assertRaisesRegex(ValueError,'repeated live'):R.settings_receipt(self.d)
    def test_settings_live_marker_and_exact_raw_restore(self):
        self.settings();self.rows[-1]['observingMarker']=None;self.rows_write()
        with self.assertRaisesRegex(ValueError,'during native live'):R.prove_host(self.d,'settings',self.v)
        self.settings();(self.d/'host-after-appearance.xml').write_bytes(b'<map><boolean name="paper-covers" value="false"/></map>')
        with self.assertRaisesRegex(ValueError,'XML hash'):R.prove_host(self.d,'settings',self.v)
    def test_reject_duplicate_or_unsafe_raw_xml(self):
        for data in [b'<!DOCTYPE map [<!ENTITY x "a">]><map/>',b'<map><int name="paper-grid" value="42"/><int name="paper-grid" value="42"/></map>',b'<map><int name="unknown" value="42"/></map>']:
            with self.assertRaises(ValueError):R.preference_xml(data,R.APPEARANCE)
    def test_exact_copy_and_unavailable_mapping_is_honest(self):
        self.attachment();v,h=R.attachment_receipt(self.d);self.assertEqual(v['mappedAlias'],'UNAVAILABLE')
    def test_exact_mapped_alias_bytes_and_distinct_uri(self):
        self.attachment('PASS');self.assertEqual(R.attachment_receipt(self.d)[0]['mappedAlias'],'PASS');self.v['mappedUri']=self.v['sourceUri'];self.copy_native()
        with self.assertRaisesRegex(ValueError,'mapped provider alias'):R.attachment_receipt(self.d)
    def test_wrong_raw_copy_source_alias_truncation_cleanup_rejected(self):
        self.attachment();(self.d/'destination-after.bin').write_bytes(R.EXPECTED_FILES['destination-after.bin']+b'\x08')
        with self.assertRaisesRegex(ValueError,'provider bytes'):R.attachment_receipt(self.d)
        self.attachment();self.v['destinationUri']=self.v['sourceUri'];self.copy_native()
        with self.assertRaisesRegex(ValueError,'separate owned'):R.attachment_receipt(self.d)
        self.attachment();self.v['privateUri']=self.v['privateUri'].replace('/editor_media/','/wrong/');self.copy_native()
        with self.assertRaisesRegex(ValueError,'separate owned'):R.attachment_receipt(self.d)
        self.attachment();self.v['cleanup']['privateDeleted']=False;self.copy_native()
        with self.assertRaisesRegex(ValueError,'cleanup absent'):R.attachment_receipt(self.d)
    def test_native_receipt_hash_and_pid_must_match(self):
        self.attachment();self.v['pid']=PID+1;self.write('receipt.json',self.v)
        with self.assertRaisesRegex(ValueError,'hash/PID'):R.attachment_receipt(self.d)
    def test_attachment_independent_notebook_absence(self):
        self.attachment();(self.d/'preflight.txt').write_text('serial=emulator-5556\nbootId='+BOOT+'\n');self.write('host-before.json',self.row(1,None,dict(notebook=None)));self.write('host-after.json',self.row(2,None,dict(notebook=None)))
        self.assertTrue(R.prove_host(self.d,'attachment',self.v)['actualNotebookAbsentBeforeAfter'])
        self.write('host-after.json',self.row(2,None,dict(notebook='a'*64)))
        with self.assertRaisesRegex(ValueError,'notebook mutated'):R.prove_host(self.d,'attachment',self.v)
if __name__=='__main__':unittest.main()
