"""SYNTHETIC verifier unit tests only; never run a simulator or app."""
import json,tempfile,unittest
from pathlib import Path
from unittest.mock import patch
import paper_iphone_active_recovery_receipt as R
import paper_iphone_active_recovery_observer as O

def uid(i):return f'AAAAAAAA-0000-4000-8000-{i:012}'
GUEST,CONTAINER,A,B,S,C,REV=map(uid,range(1,8));OLD=101;NEW=102
def bytes_(value):return json.dumps(value,ensure_ascii=False,sort_keys=True).encode()
class Tests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.d=Path(self.tmp.name);self.g=dict(udid=GUEST,theme='Light');self.ready=dict(schemaVersion=1,stage='phase1-background-ready',appPid=OLD,state='runningBackground')
        def note(id,title,body):return dict(id=id,title=title,body=body,richVersion=1,updatedAt=10)
        self.base=dict(version=6,notes=[note(uid(100+i),'Prior '+str(i),'Synthetic fixture') for i in range(30)],folders=[],tags=[],collections=[],recentSearches=[],revisions=[])
        self.original=note(A,R.ORIGINAL_TITLE,R.ORIGINAL_BODY);self.separate=note(B,R.B_TITLE,R.B_BODY)
        self.old=dict(self.base,notes=self.base['notes']+[self.original]);self.afterB=dict(self.old,notes=self.old['notes']+[self.separate]);self.final=dict(self.afterB,version=10,notes=self.base['notes']+[dict(self.original,title=R.TITLE,body=R.BODY,updatedAt=20),self.separate],revisions=[dict(id=REV,note=self.original,capturedAt=20)])
        self.journal=dict(version=1,recovery=dict(sessionID=S,sequence=3,draft=dict(id=A,title=R.TITLE,body=R.BODY,attachments=[],original=self.original)))
        self.claim=dict(self.journal,recovery=dict(self.journal['recovery'],sessionID=C));self.emit()
    def tearDown(self):self.tmp.cleanup()
    def write(self,name,x):(self.d/name).write_bytes(bytes_(x))
    def leaf(self,book,journal=None):return dict(notebook=bytes_(book),journal=bytes_(journal) if journal is not None else None,draft=None,media=None)
    def row(self,time,pid,x,container=CONTAINER):return dict(guest=GUEST,container=container,monotonicNs=time,pid=pid,processRows=[] if pid is None else [f'{pid}\t0\tUIKitApplication:com.grapsee.notes[0x123][rb-legacy]'],private={k:R.digest(v) if v is not None else None for k,v in x.items()})
    def point(self,label,time,pid,x):
        for k,v in x.items():
            p=self.d/f'host-{label}-{k}.json'
            if v is not None:p.write_bytes(v)
            elif p.exists():p.unlink()
        self.write(f'host-{label}.json',self.row(time,pid,x))
    def sample(self,phase,samples):
        for p in self.d.glob(f'host-{phase}-*-*.json'):p.unlink()
        inventory={};rows=[]
        for t,pid,x in samples:
            rows.append(self.row(t,pid,x))
            for k,v in x.items():
                if v is None:continue
                h=R.digest(v);(self.d/f'host-{phase}-{k}-{h}.json').write_bytes(v);inventory[k+':'+h]=len(v)
        self.write(f'host-{phase}-retained.json',inventory);(self.d/f'host-{phase}-observations.jsonl').write_bytes(b'\n'.join(map(bytes_,rows))+b'\n')
    def emit(self):
        self.write('host-initial.json',dict(guest=GUEST,appContainerAbsent=True,runnerContainerAbsent=True,processAbsent=True,monotonicNs=1))
        old=self.leaf(self.old,self.journal);self.point('phase1',5,OLD,old);self.point('before-terminate',6,OLD,old);self.point('after-terminate',7,None,old);self.point('after-phase2',12,None,self.leaf(self.final))
        self.write('host-terminate.json',dict(guest=GUEST,package=O.APP,oldAppPid=OLD,actualCommand='xcrun simctl terminate '+GUEST+' '+O.APP,status=0));(self.d/'host-terminate-stdout.txt').write_bytes(b'');(self.d/'host-terminate-stderr.txt').write_bytes(b'')
        self.sample('phase1',[(2,OLD,self.leaf(self.base)),(3,OLD,self.leaf(self.old)),(4,OLD,old)])
        self.sample('phase2',[(8,None,old),(9,NEW,old),(10,NEW,self.leaf(self.afterB,self.journal)),(11,NEW,self.leaf(self.afterB,self.claim))])
    def verify(self):return R.prove_records(self.d,self.g,self.ready)
    def test_exact_recovery_same_udid_raw_new_process(self):
        result=self.verify();self.assertEqual(result['oldPid'],OLD);self.assertEqual(result['newPid'],NEW);self.assertEqual(result['fixtureNoteCount'],30);self.assertEqual(result['actualClaimSamples'],1)
    def test_new_app_pid_and_exact_container_required(self):
        self.sample('phase2',[(8,None,self.leaf(self.old,self.journal)),(9,OLD,self.leaf(self.old,self.journal)),(10,OLD,self.leaf(self.afterB,self.journal)),(11,OLD,self.leaf(self.afterB,self.claim))])
        with self.assertRaisesRegex(ValueError,'distinct'):self.verify()
        self.emit();p=self.d/'host-after-terminate.json';x=json.loads(p.read_bytes());x['container']=uid(99);self.write(p.name,x)
        with self.assertRaisesRegex(ValueError,'same-container'):self.verify()
    def test_wrong_journal_claim_and_missing_phase2_B_rejected(self):
        self.claim=dict(self.journal,recovery=dict(self.journal['recovery'],sessionID=C,sequence=4));self.emit()
        with self.assertRaisesRegex(ValueError,'sequence changed'):self.verify()
        self.claim=dict(self.journal,recovery=dict(self.journal['recovery'],sessionID=C));self.emit()
        self.sample('phase2',[(8,None,self.leaf(self.old,self.journal)),(9,NEW,self.leaf(self.old,self.journal)),(10,NEW,self.leaf(self.old,self.journal)),(11,NEW,self.leaf(self.afterB,self.claim))])
        with self.assertRaisesRegex(ValueError,'sequence missing'):self.verify()
    def test_wrong_B_or_prior_fixture_or_original_history_rejected(self):
        self.final['notes'][-1]=dict(self.separate,body='wrong');self.emit()
        with self.assertRaisesRegex(ValueError,'ordinary synthetic note'):self.verify()
        self.final['notes'][-1]=self.separate;self.final['notes'][0]=dict(self.base['notes'][0],title='wrong');self.emit()
        with self.assertRaisesRegex(ValueError,'prior note metadata'):self.verify()
        self.final['notes'][0]=self.base['notes'][0];self.final['revisions'][0]['note']=self.separate;self.emit()
        with self.assertRaisesRegex(ValueError,'original A revision'):self.verify()
    def test_actual_raw_marker_and_termination_only_if_current(self):
        (self.d/'host-phase1-ready.json').write_bytes(bytes_(self.ready))
        with patch.object(O,'ready',return_value=None),patch.object(O.D,'command') as command:
            with self.assertRaisesRegex(ValueError,'changed before termination'):O.terminate(GUEST,self.d)
            command.assert_not_called()
    def test_wrong_raw_after_termination_rejected(self):
        self.point('after-terminate',7,None,self.leaf(self.old,self.claim))
        with self.assertRaisesRegex(ValueError,'exact old app termination'):self.verify()
    def test_complete_original_xcresult_inventory(self):
        r=self.d/'Native.xcresult';r.mkdir();(r/'Data').mkdir();files={}
        for name,data in [('Info.plist',b'synthetic info'),('Data/1',b'synthetic result'),('Data/2',b'synthetic attachments')]:
            (r/name).write_bytes(data);files[name]=dict(bytes=len(data),sha256=R.digest(data))
        self.write('actual-xcresult-inventory.json',files);self.assertEqual(R.original_result_bundle(self.d)['fileCount'],3)
        (r/'Data/2').write_bytes(b'wrong')
        with self.assertRaisesRegex(ValueError,'inventory/hash'):R.original_result_bundle(self.d)
        (r/'Data/2').unlink()
        with self.assertRaisesRegex(ValueError,'inventory/hash'):R.original_result_bundle(self.d)
    def test_reject_wrong_actual_background_marker(self):
        bad=dict(self.ready,state='runningForeground')
        with patch.object(O,'marker',return_value=bytes_(bad)),patch.object(O,'stable') as stable:
            with self.assertRaisesRegex(ValueError,'background handshake'):O.ready(GUEST)
            stable.assert_not_called()
    def test_phase1_true_latest_current_pid_and_exact_original(self):
        sample=self.leaf(self.old,self.journal);meta=self.row(5,OLD,sample)
        with patch.object(O,'marker',return_value=bytes_(self.ready)),patch.object(O,'stable',return_value=(sample,meta)):
            self.assertEqual(O.ready(GUEST)[1],self.ready)
        altered=self.row(5,NEW,sample)
        with patch.object(O,'marker',return_value=bytes_(self.ready)),patch.object(O,'stable',return_value=(sample,altered)):
            with self.assertRaisesRegex(ValueError,'current app/private journal'):O.ready(GUEST)
if __name__=='__main__':unittest.main()
