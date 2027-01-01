"""Pure SYNTHETIC strict receipt regression, no native execution."""
import json,tempfile,unittest
from pathlib import Path
import paper_android_active_recovery_duplicate_receipt as R
def ident(i):return f"00000000-0000-4000-8000-{i:012}"
def encode(v):return json.dumps(v,sort_keys=True).encode()
def write(p,v):p.write_bytes(encode(v))
A,B,TOKEN,SESSION,BOOT=map(ident,range(1,6))
def draft(i,content):return dict(version=4,draftId=i,original=None,title=content[0],body=content[1],attachments=[],tags=[],richVersion=1,runs=[],folder=None,pinned=False,favorite=False,checklist=False,customCover=None)
def note(i,content):return dict(id=i,title=content[0],body=content[1],attachments=[],tags=[],richVersion=1,runs=[],folderId=None,pinned=False,favorite=False,archived=False,checklist=False,customCover=None,committedDraftId=i)
class DuplicateReceiptTests(unittest.TestCase):
    def setUp(self):
        self.t=tempfile.TemporaryDirectory();self.d=Path(self.t.name)
        self.ordinary=draft(A,R.ORDINARY);self.explicit=draft(B,R.COMMITTED)
        self.media=dict(self.explicit,mediaHandoff=[TOKEN,B,"picker","-1","-1",R.digest(encode(self.explicit))])
        self.journal=dict(version=2,sessionId=SESSION,sequence=1,draft=self.explicit,explicitBaseFingerprint=R.digest(encode(self.explicit)),mediaBaseToken=TOKEN,mediaBaseFingerprint=R.digest(encode(self.media)))
        self.old=dict(version=6,notes=[note(A,R.ORDINARY)],folders=[],tags=[],collections=[],recentSearches=[])
        self.book=dict(self.old,notes=[note(A,R.ORDINARY),note(B,R.COMMITTED)])
        self.guest=dict(serial="emulator-5556",bootId=BOOT);self.emit()
    def tearDown(self):self.t.cleanup()
    def emit(self):
        data=dict(ordinaryExplicit=self.ordinary,ordinaryBook=self.old,book=self.book,explicit=self.explicit,media=self.media,journal=self.journal,final=self.book)
        paths={"ordinaryExplicit":"ordinary-explicit-before.json","ordinaryBook":"ordinary-notebook-saved.json","book":"committed-notebook-before.json","explicit":"committed-explicit-before.json","media":"committed-media-before.json","journal":"committed-journal-before.json","final":"committed-notebook-final.json"}
        self.data={k:encode(v) for k,v in data.items()};self.hs={k:R.digest(v) for k,v in self.data.items()}
        for k,n in paths.items():(self.d/n).write_bytes(self.data[k])
        for i in range(3):(self.d/f"ordinary-after-stale-{i}.json").write_bytes(self.data["ordinaryExplicit"])
        for k in ("explicit","media"):(self.d/f"committed-{k}-after-journal-discard.json").write_bytes(self.data[k])
        h=self.hs
        self.result=dict(ordinaryNoteId=A,committedNoteId=B,committedDraftId=B,notebookSHA256=h["book"],explicitSHA256=h["explicit"],mediaSHA256=h["media"],journalSHA256=h["journal"],actualNoResumeWhenCommitted=True,actualAllCopiesAbsent=True,actualNotebookUnchanged=True)
        write(self.d/"duplicate-result.json",self.result)
        self.ordinary_actions=dict(actualOldResumeNodeId=1,actualOldDiscardNodeId=2,actualOldLaterNodeId=3,actualNewResumeNodeId=4,actualNewDiscardNodeId=5,actualNewLaterNodeId=6,actualDifferentReviewToken=True)
        self.committed_actions=dict(actualOldDiscardNodeId=7,actualOldLaterNodeId=8,actualNewDiscardNodeId=9,actualNewLaterNodeId=10,actualDifferentReviewToken=True)
        write(self.d/"ordinary-rendered-actions.json",self.ordinary_actions);write(self.d/"committed-rendered-actions.json",self.committed_actions)
    def row(self,t,p,notebook=None,explicit=None,media=None,journal=None):
        return dict(guest="emulator-5556",bootId=BOOT,monotonicNs=t,pid=p,processRows=[] if p is None else [f"{p} com.grapsee.notes"],private=dict(notebook=notebook,explicit=explicit,media=media,journal=journal))
    def host(self):
        d=self.d;h=self.hs
        write(d/"host-initial.json",self.row(1,None));write(d/"host-after.json",self.row(10,None,h["book"]))
        (d/"host-after-notebook.json").write_bytes(self.data["book"])
        rows=[self.row(2,101,None,h["ordinaryExplicit"]),self.row(3,101,h["ordinaryBook"]),self.row(4,101,h["book"],h["explicit"],h["media"],h["journal"]),self.row(5,101,h["book"],h["explicit"],h["media"]),self.row(6,101,h["book"])]
        (d/"host-observations.jsonl").write_bytes(b"\n".join(map(encode,rows))+b"\n")
        known={}
        for k,key in (("notebook","ordinaryBook"),("notebook","book"),("explicit","ordinaryExplicit"),("explicit","explicit"),("media","media"),("journal","journal")):
            known[k+":"+h[key]]=len(self.data[key]);(d/f"host-observed-{k}-{h[key]}.json").write_bytes(self.data[key])
        write(d/"host-observed-retained.json",known);return rows
    def test_actual_pre_discard_requires_current_committed_read_and_all_raw(self):
        name="committed-pre-discard-read-identity.json";private=dict(notebook=self.hs["book"],journal=self.hs["journal"],explicit=self.hs["explicit"],media=self.hs["media"])
        row=dict(schemaVersion=1,action="discard",pid=101,actualPromptAvailable=True,actualReadAvailable=True,actualSameReferentialRead=True,
            actualCurrentDeskRoute=True,actualReadyForAction=True,actualPromptRecordMatchesExpected=True,actualCurrentRecordMatchesExpected=True,
            actualDiskRecordMatchesExpected=True,actualNotebookStatus="ALREADY_COMMITTED",actualCanResume=False,actualExactCheckpointBase=True,
            actualSameEditorCheckpointOwners=True,sessionId=SESSION,sequence=1,draftId=B,privateSHA256=private)
        write(self.d/name,row)
        self.assertEqual(R.J.prove_pre_action_read_identity(self.d,name,"discard",101,self.journal,private)["proof"],row)
        for key,value in (("actualSameReferentialRead",False),("actualNotebookStatus","EDITABLE"),("actualCanResume",True),("actualReadAvailable",False),
            ("actualExactCheckpointBase",False),("actualSameEditorCheckpointOwners",False),("action","resume"),("draftId",A),
            ("privateSHA256",dict(private,media=None))):
            with self.subTest(key=key):
                write(self.d/name,dict(row,**{key:value}))
                with self.assertRaises(ValueError):R.J.prove_pre_action_read_identity(self.d,name,"discard",101,self.journal,private)
    def test_exact_duplicate_base_media_and_final_note_records(self):
        x,_,_,actions=R.prove_records(self.d);self.assertEqual(x["committedNoteId"],B);self.assertTrue(actions["ordinary"]["actualDifferentReviewToken"])
    def test_old_native_modal_cannot_reuse_node_or_change_bytes(self):
        self.ordinary_actions["actualNewResumeNodeId"]=1;write(self.d/"ordinary-rendered-actions.json",self.ordinary_actions)
        with self.assertRaisesRegex(ValueError,"incarnation reused"):R.prove_records(self.d)
        self.emit();(self.d/"ordinary-after-stale-2.json").write_bytes(b"wrong")
        with self.assertRaisesRegex(ValueError,"changed bytes"):R.prove_records(self.d)
    def test_wrong_media_fingerprint_or_unsafe_resume_rejected(self):
        self.journal["mediaBaseFingerprint"]="a"*64;self.emit()
        with self.assertRaisesRegex(ValueError,"exact base"):R.prove_records(self.d)
        self.journal["mediaBaseFingerprint"]=R.digest(encode(self.media));self.emit()
        self.result["actualNoResumeWhenCommitted"]=False;write(self.d/"duplicate-result.json",self.result)
        with self.assertRaisesRegex(ValueError,"flags absent"):R.prove_records(self.d)
    def test_final_notebook_and_other_copy_exact(self):
        (self.d/"committed-notebook-final.json").write_bytes(b"wrong")
        with self.assertRaisesRegex(ValueError,"final bytes"):R.prove_records(self.d)
        self.emit();(self.d/"committed-media-after-journal-discard.json").write_bytes(b"wrong")
        with self.assertRaisesRegex(ValueError,"other recovery copy"):R.prove_records(self.d)
    def test_actual_host_same_process_and_all_three_ordered(self):
        self.host();x=R.prove_host(self.d,self.guest,101,self.data,self.hs)
        self.assertEqual(x["actualOrderedProtectedSampleIndexes"],[0,2,3])
    def test_host_rejects_changed_pid_or_boot_or_journal_still_present(self):
        rows=self.host();rows[2]["pid"]=102;rows[2]["processRows"]=["102 com.grapsee.notes"]
        (self.d/"host-observations.jsonl").write_bytes(b"\n".join(map(encode,rows))+b"\n")
        with self.assertRaisesRegex(ValueError,"single-process"):R.prove_host(self.d,self.guest,101,self.data,self.hs)
        rows=self.host();rows[2]["bootId"]=ident(9)
        (self.d/"host-observations.jsonl").write_bytes(b"\n".join(map(encode,rows))+b"\n")
        with self.assertRaisesRegex(ValueError,"same guest"):R.prove_host(self.d,self.guest,101,self.data,self.hs)
        self.host();write(self.d/"host-after.json",self.row(10,None,self.hs["book"],journal=self.hs["journal"]))
        with self.assertRaisesRegex(ValueError,"fresh/final"):R.prove_host(self.d,self.guest,101,self.data,self.hs)
    def test_host_missing_journal_only_discard_or_changed_raw(self):
        rows=self.host();rows[3]=rows[2].copy();rows[3]["monotonicNs"]=5
        (self.d/"host-observations.jsonl").write_bytes(b"\n".join(map(encode,rows))+b"\n")
        with self.assertRaisesRegex(ValueError,"stable sample"):R.prove_host(self.d,self.guest,101,self.data,self.hs)
        self.host();(self.d/f"host-observed-media-{self.hs['media']}.json").write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError,"raw mismatch"):R.prove_host(self.d,self.guest,101,self.data,self.hs)
    def test_modal_geometry_both_real_distinct_full_actions(self):
        def action(tag,label,id,cy):
            return dict(tag=tag,label=label,nodeId=id,density=2.25,semanticSize=[200,108],composeBounds=[20,cy,220,cy+108],scrollBounds=[0,0,720,934],nativeBounds=[105,552+cy,305,660+cy],windowBounds=[85,552,805,1486],nativeWindowId=12,visibleEnabledUniqueNativeAction=True,nativeHierarchySHA256="a"*64,nativeScreenshotSHA256="b"*64,axReadinessSHA256="c"*64)
        a=action("active-recovery-later","Later",3,600);z=action("active-recovery-discard","Discard recovery copy",4,720)
        row=dict(dialogNodeId=1,scrollNodeId=2,actualRetainedOwner=True,actualRawUnchangedBeforeTouch=True,other=a,selected=z)
        self.assertEqual(R.prove_modal_geometry(row,z["tag"]),row)
        def sample(t):
            return dict(uptimeMillis=t,rootPackage="com.grapsee.notes",rootWindowId=12,rootBounds=z["windowBounds"][:],
                rootMatchesModal=True,expectedNativeBounds=z["nativeBounds"][:],candidates=[z["nativeBounds"][:]],actualSameOwnerAndRaw=True)
        first=sample(100);first["candidates"]=[]
        ready=dict(dialogNodeId=1,scrollNodeId=2,actionNodeId=4,tag=z["tag"],label=z["label"],modalBounds=[0,0,720,934],
            scrollBounds=z["scrollBounds"],actionBounds=z["composeBounds"],observations=[first,sample(300),sample(500)],
            acceptedWindowId=12,stableSamples=2,stableDurationMillis=200)
        self.assertEqual(R.prove_ax_ready(ready,row,z),ready)
        import copy
        for key,mutation in (
            ("wrong-window",lambda x:x["observations"][-1].update(rootWindowId=13)),
            ("ambiguous",lambda x:x["observations"][-1]["candidates"].append(z["nativeBounds"])),
            ("raw",lambda x:x["observations"][-1].update(actualSameOwnerAndRaw=False)),
            ("short",lambda x:x.update(stableDurationMillis=159)),
            ("different-action",lambda x:x.update(actionNodeId=5)),
            ("wrong-root",lambda x:x["observations"][-1].update(rootBounds=[0,0,891,1980])),
            ("non-continuous",lambda x:x["observations"][-2].update(candidates=[]))):
            with self.subTest(ax=key):
                broken=copy.deepcopy(ready);mutation(broken)
                with self.assertRaises(ValueError):R.prove_ax_ready(broken,row,z)
        import copy
        for key,mutation in (("clipped",lambda x:x["selected"].update(nativeBounds=[105,1272,305,1326])),
           ("outside",lambda x:x["selected"].update(scrollBounds=[0,0,720,780])),
           ("wrong-id",lambda x:x["selected"].update(nodeId=3)),
           ("wrong-label",lambda x:x["selected"].update(label="Later")),
           ("moved",lambda x:x["selected"].update(nativeBounds=[105,1273,305,1381])),
           ("stale",lambda x:x.update(actualRetainedOwner=False))):
            with self.subTest(key=key):
                broken=copy.deepcopy(row);mutation(broken)
                with self.assertRaises(ValueError):R.prove_modal_geometry(broken,z["tag"])
if __name__=="__main__":unittest.main()
