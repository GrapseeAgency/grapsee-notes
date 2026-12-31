"""Synthetic parser-only fixtures. NEVER actual device or UI acceptance."""
import json,unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from copy import deepcopy
import paper_android_active_recovery_media_receipt as r

AID="00000000-0000-4000-8000-000000000001";BID="00000000-0000-4000-8000-000000000002"
AT="00000000-0000-4000-8000-000000000003";BT="00000000-0000-4000-8000-000000000004"
SA="00000000-0000-4000-8000-000000000005";SP="00000000-0000-4000-8000-000000000006";SC="00000000-0000-4000-8000-000000000007"
BOOT="00000000-0000-4000-8000-000000000008";PID=1234
def enc(o):return json.dumps(o,ensure_ascii=False,separators=(",",":"),sort_keys=True).encode()
def draft(id,content):
    return dict(version=4,draftId=id,original=None,title=content[0],body=content[1],folder=None,initialFolder=None,
      newTags=[],newFavorite=False,newArchived=False,newPinned=False,needsAttachment=False,checklist=False,initialChecklist=False,
      tags=[],favorite=False,pinned=False,attachments=[],art=None,created=100,modified=300,richVersion=1,runs=[],initialRichBody=None,
      initialRuns=[],themeIndex=None,paperColor=None,penColor=None,customCover=None)
def journal(d,s,seq=1,token=None,h=None):
    return dict(version=2,sessionId=s,sequence=seq,draft=d,explicitBaseFingerprint=None,mediaBaseToken=token,mediaBaseFingerprint=h)
class MediaReceiptTests(unittest.TestCase):
    def setUp(self):
        self.tmp=TemporaryDirectory();self.d=Path(self.tmp.name);ad=draft(AID,r.A);bd=draft(BID,r.B)
        am=dict(ad,mediaHandoff=[AT,AID,"picker","-1","-1",""]);bm=dict(bd,mediaHandoff=[BT,BID,"picker","0","0",""])
        n=dict(id=BID,title=r.B[0],body=r.B[1],updatedAt=500,folderId=None,pinned=False,favorite=False,archived=False,
           tags=[],attachments=[],viewedAt=None,artIndex=None,createdAt=100,checklist=False,committedDraftId=BID,richVersion=1,runs=[],
           themeIndex=None,paperColor=None,penColor=None,customCover=None)
        book=dict(version=6,notes=[n],folders=[dict(id=x.lower(),name=x,art=i,color=0,icon=0,description="",cover=-1)
             for i,x in enumerate(("Personal","Work","Study","Projects","Ideas","Reading"))],tags=[],collections=[],recentSearches=[])
        self.rec=dict(aBefore=journal(ad,SA,2),aPicker=journal(ad,SP,1,AT,r.digest(enc(am))),aMedia=am,
          aAfter=journal(ad,SC),bMedia=bm,bAfter=bm,aDuringB=journal(ad,SC),book=book,aFinal=journal(ad,SC))
        self.data={k:enc(v) for k,v in self.rec.items()};self.hs={k:r.digest(v) for k,v in self.data.items()}
        self.result=dict(actualPid=PID,actualNewActivityModel=True,aDraftId=AID,bDraftId=BID,bNoteId=BID,
          aBeforeSession=SA,aPickerSession=SP,aAfterSession=SC,actualAProvider="com.google.android.documentsui",
          actualBProvider="com.android.documentsui",actualAJournalKept=True,actualBMediaRemovedAfterSave=True,actualExplicitAbsent=True)
        self.result.update({k:self.hs[v] for k,v in r.HASH_MAP.items()})
        self.guest=dict(serial="emulator-5556",bootId=BOOT)
        self.put_native()
    def tearDown(self):self.tmp.cleanup()
    def put_native(self):
        for k,n in r.NAMES.items():(self.d/n).write_bytes(self.data[k])
        (self.d/"media-result.json").write_bytes(enc(self.result))
    def row(self,seq,j=None,m=None,e=None,n=None,pid=PID):
        return dict(guest=self.guest["serial"],bootId=BOOT,monotonicNs=seq,pid=pid,
          processRows=[] if pid is None else [f"{pid} com.grapsee.notes"],private=dict(notebook=n,explicit=e,media=m,journal=j))
    def host(self,variant=None):
        h=self.hs;partial=enc(journal(dict(self.rec["aBefore"]["draft"],body="",modified=200),SA,1))
        explicit=enc({k:v for k,v in self.rec["bMedia"].items() if k!="mediaHandoff"})
        raw={("journal",r.digest(partial)):partial,("explicit",r.digest(explicit)):explicit}
        for k in ("aBefore","aPicker","aAfter"):raw["journal",h[k]]=self.data[k]
        for k in ("aMedia","bMedia"):raw["media",h[k]]=self.data[k]
        raw["notebook",h["book"]]=self.data["book"]
        rows=[self.row(2,j=r.digest(partial)),self.row(3,j=h["aBefore"]),self.row(4,j=h["aPicker"],m=h["aMedia"]),
              self.row(5,j=h["aAfter"]),self.row(6,j=h["aAfter"],m=h["bMedia"]),self.row(7,j=h["aAfter"],m=h["bMedia"],e=r.digest(explicit)),
              self.row(8,j=h["aAfter"],n=h["book"])]
        if variant:variant(rows,raw)
        initial=self.row(1,pid=None);after=self.row(9,j=h["aAfter"],n=h["book"])
        (self.d/"host-initial.json").write_bytes(enc(initial));(self.d/"host-after.json").write_bytes(enc(after))
        (self.d/"host-after-notebook.json").write_bytes(self.data["book"]);(self.d/"host-after-journal.json").write_bytes(self.data["aAfter"])
        (self.d/"host-observations.jsonl").write_bytes(b"\n".join(enc(x) for x in rows)+b"\n")
        inventory={}
        for p in self.d.glob("host-observed-*-*.json"):p.unlink()
        for x in rows:
            for k,sha in x["private"].items():
                if sha is None or (k,sha) not in raw:continue
                payload=raw[k,sha];(self.d/f"host-observed-{k}-{sha}.json").write_bytes(payload);inventory[k+":"+sha]=len(payload)
        (self.d/"host-observed-retained.json").write_bytes(enc(inventory))
    def verify(self):
        result,data,hs,rec=r.prove_records(self.d)
        return r.prove_host(self.d,self.guest,PID,data,hs,rec,result)
    def test_parser_only_real_schema_and_legitimate_intermediate_states(self):
        self.host();x=self.verify();self.assertEqual(x["actualPartialTitleOnlySnapshots"],1);self.assertEqual(x["actualOrderedProtectedSampleIndexes"],[2,3,4,6])
    def test_wrong_a_bridge_ticket_or_exact_raw_loss_rejected(self):
        for k in ("aPicker","aFinal"):
            with self.subTest(k=k):
                old=self.data[k];v=deepcopy(self.rec[k]);v["mediaBaseToken"]=BT;self.data[k]=enc(v)
                self.put_native()
                with self.assertRaises(ValueError):r.prove_records(self.d)
                self.data[k]=old;self.put_native()
    def test_missing_independent_A_picker_rejected(self):
        self.host(lambda rows,_:rows.pop(2))
        with self.assertRaisesRegex(ValueError,"stable sample"):self.verify()
    def test_unrelated_or_B_journal_rejected(self):
        def mutation(rows,raw):
            value=enc(journal(draft(BID,r.B),SC));h=r.digest(value);raw["journal",h]=value;rows[5]["private"]["journal"]=h
        self.host(mutation)
        with self.assertRaises(ValueError):self.verify()
    def test_fresh_unrelated_explicit_checkpoint_rejected(self):
        def mutation(rows,raw):
            value=enc(draft(AID,r.A));h=r.digest(value);raw["explicit",h]=value;rows[5]["private"]["explicit"]=h
        self.host(mutation)
        with self.assertRaises(ValueError):self.verify()
    def test_A_lost_after_Cancel_rejected_even_if_final_present(self):
        self.host(lambda rows,_:rows[5]["private"].__setitem__("journal",None))
        with self.assertRaisesRegex(ValueError,"removed/replaced"):self.verify()
    def test_actual_same_process_and_final_bytes_required(self):
        self.host(lambda rows,_:rows[5].update(pid=555,processRows=["555 com.grapsee.notes"]))
        with self.assertRaises(ValueError):self.verify()
        self.host();(self.d/"host-after-journal.json").write_bytes(b"{}")
        with self.assertRaises(ValueError):self.verify()
    def test_synthetic_stage_parser_requires_exact_back_and_same_native_pid(self):
        stages=["actual disposable recovery media Paper Light","touch home-new-note","touch editor-attach",r.MARKERS[0],
                "actual physical Back on native DocumentsUI "+self.result["actualAProvider"],r.MARKERS[1],r.MARKERS[2],
                "touch active-recovery-later",r.MARKERS[3],"touch home-new-note","touch editor-attach",r.MARKERS[4],
                "actual physical Back on native DocumentsUI "+self.result["actualBProvider"],r.MARKERS[5],
                "touch editor-save","touch tab-more","touch paper-more-draft-desk",r.MARKERS[6]]
        def write(values,foreign=False):
            lines=[f"{i+100} actual {x}" for i,x in enumerate(values)]
            (self.d/"native-stages.txt").write_text("\n".join(lines)+"\n")
            (self.d/"native-logcat.txt").write_text("\n".join(f"I/PaperActiveRecoveryMediaNative({555 if foreign and i==5 else PID}): {x}" for i,x in enumerate(lines))+"\n")
        write(stages);self.assertEqual(r.stage_proof(self.d,"Light",[] )["actualProviderBacks"],2)
        for values,foreign in ((stages,True),(stages[:12]+stages[13:],False),(stages[:4]+["actual physical Back on native DocumentsUI com.grapsee.notes"]+stages[5:],False)):
            write(values,foreign)
            with self.assertRaises(ValueError):r.stage_proof(self.d,"Light",[])
    def test_missing_actual_native_never_passes(self):
        self.assertFalse(r.seal(self.d,"a"*40)["gatePassed"])

if __name__=="__main__":unittest.main()
