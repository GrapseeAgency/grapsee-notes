"""Pure SYNTHETIC verifier tests only. Never creates native evidence or an AVD."""
import json, tempfile, unittest
from pathlib import Path
from unittest.mock import patch
import paper_android_active_journal_receipt as R
import paper_android_active_journal_observer as O

def ident(i):return f"00000000-0000-4000-8000-{i:012}"
def encode(v):return json.dumps(v,ensure_ascii=False,sort_keys=True).encode()
def write(p,v):p.write_bytes(encode(v))
A,E,B,S,C,REV,BOOT=map(ident,range(1,8))

def note(id,title,body,commit=None):
    return dict(id=id,title=title,body=body,updatedAt=123,folderId=None,pinned=False,favorite=False,archived=False,tags=[],attachments=[],viewedAt=None,artIndex=None,createdAt=120,checklist=False,committedDraftId=commit or id,richVersion=1,runs=[],themeIndex=None,paperColor=None,penColor=None,customCover=None)

class JournalReceiptTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.d=Path(self.tmp.name)
        self.a=note(A,R.ORIGINAL_TITLE,R.ORIGINAL_BODY);self.b=note(B,R.B_TITLE,R.B_BODY)
        self.old=dict(version=6,notes=[self.a],folders=[],tags=[],collections=[],recentSearches=[])
        self.after=dict(self.old,notes=[self.a,self.b])
        self.final=dict(self.after,version=10,notes=[dict(self.a,title=R.TITLE,body=R.BODY,updatedAt=140,committedDraftId=E),self.b],revisions=[dict(id=REV,note=self.a,capturedAt=140)])
        aliases={"updatedAt":"updated","folderId":"folder","viewedAt":"viewed","artIndex":"art","createdAt":"created","committedDraftId":"commit"}
        self.j=dict(version=2,sessionId=S,sequence=6,draft=dict(draftId=E,version=4,title=R.TITLE,body=R.BODY,attachments=[],original={aliases.get(k,k):v for k,v in self.a.items()}),explicitBaseFingerprint=None,mediaBaseToken=None,mediaBaseFingerprint=None)
        self.claim=dict(self.j,sessionId=C)
        self.guest=dict(serial="emulator-5556",bootId=BOOT)
        self.emit()
    def tearDown(self):self.tmp.cleanup()
    def emit(self):
        paths={"old":"phase1-notebook-before-interruption.json","journal":"phase1-journal-stopped.json","afterB":"phase2-notebook-after-B.json","afterBJournal":"phase2-journal-after-B.json","claimed":"phase2-journal-claimed.json","final":"phase2-notebook-final.json"}
        self.raw={k:encode(v) for k,v in dict(old=self.old,journal=self.j,afterB=self.after,afterBJournal=self.j,claimed=self.claim,final=self.final).items()}
        self.hs={k:R.digest(v) for k,v in self.raw.items()}
        for k,p in paths.items():(self.d/p).write_bytes(self.raw[k])
        h=self.hs
        self.ready=dict(pid=101,actualLifecycle="CREATED",actualStopped=True,noteId=A,draftId=E,sessionId=S,sequence=6,earlierSequence=5,originalNotebookSHA256=h["old"],journalSHA256=h["journal"])
        self.result=dict(priorPid=101,pid=102,noteId=A,draftId=E,bNoteId=B,bDraftId=B,originalSessionId=S,claimedSessionId=C,sequence=6,originalNotebookSHA256=h["old"],originalJournalSHA256=h["journal"],afterBNotebookSHA256=h["afterB"],claimedJournalSHA256=h["claimed"],finalNotebookSHA256=h["final"],actualJournalAbsent=True,actualExplicitAbsent=True,actualMediaAbsent=True,actualOriginalRevisionRetained=True,actualSeparateBUnchanged=True)
        write(self.d/"phase1-ready.json",self.ready);write(self.d/"phase2-result.json",self.result)
    def row(self,t,p,book=None,journal=None):
        return dict(guest=self.guest["serial"],bootId=BOOT,monotonicNs=t,pid=p,processRows=[] if p is None else [f"{p} com.grapsee.notes"],private=dict(notebook=book,journal=journal,explicit=None,media=None))
    def host(self):
        h=self.hs;r=self.raw;d=self.d
        for name in ("phase1","immediately-before-stop","after-stop","after-phase2"):
            (d/f"host-{name}-ready.json").write_bytes((d/"phase1-ready.json").read_bytes())
        write(d/"host-initial-ready-state.json",dict(guest=self.guest["serial"],bootId=BOOT,pid=None,privateReadyPresent=False))
        (d/"phase1-observer.log").write_text("ACTUAL_PRIVATE_READY_WAIT attempts=1 elapsedSeconds=0\nACTUAL_PRIVATE_READY_OBSERVED attempts=2\n")
        write(d/"host-initial.json",self.row(1,None))
        for label,t,p,book,j in (("phase1",2,101,"old","journal"),("immediately-before-stop",3,101,"old","journal"),("after-stop",4,None,"old","journal"),("after-phase2",12,None,"final",None)):
            write(d/f"host-{label}.json",self.row(t,p,h[book],h[j] if j else None))
            (d/f"host-{label}-notebook.json").write_bytes(r[book])
            if j:(d/f"host-{label}-journal.json").write_bytes(r[j])
        write(d/"host-force-stop.json",dict(guest=self.guest["serial"],bootId=BOOT,package=R.PKG,actualPid=101,actualCommand="am force-stop "+R.PKG,status=0))
        for leaf in ("stdout","stderr"):(d/f"host-force-stop-{leaf}.txt").write_bytes(b"")
        rows=[self.row(5,None,h["old"],h["journal"]),self.row(6,102,h["old"],h["journal"]),self.row(7,102,h["afterB"],h["journal"]),self.row(8,102,h["afterB"],h["claimed"]),self.row(9,102,h["final"],None)]
        (d/"host-phase2-observations.jsonl").write_bytes(b"\n".join(map(encode,rows))+b"\n")
        known={}
        for key,kind in (("old","notebook"),("afterB","notebook"),("final","notebook"),("journal","journal"),("claimed","journal")):
            known[kind+":"+h[key]]=len(r[key]);(d/f"host-phase2-{kind}-{h[key]}.json").write_bytes(r[key])
        write(d/"host-phase2-retained.json",known)
        return rows
    def verify_host(self):return R.prove_host(self.d,self.guest,self.ready,self.result,self.raw,self.hs)
    def test_actual_pre_resume_requires_referential_read_and_exact_raw(self):
        name="phase2-pre-resume-read-identity.json";private=dict(notebook=self.hs["afterB"],journal=self.hs["journal"],explicit=None,media=None)
        row=dict(schemaVersion=1,action="resume",pid=102,actualPromptAvailable=True,actualReadAvailable=True,actualSameReferentialRead=True,
            actualCurrentDeskRoute=True,actualReadyForAction=True,actualPromptRecordMatchesExpected=True,actualCurrentRecordMatchesExpected=True,
            actualDiskRecordMatchesExpected=True,actualNotebookStatus="EDITABLE",actualCanResume=True,actualExactCheckpointBase=True,
            actualSameEditorCheckpointOwners=True,sessionId=S,sequence=6,draftId=E,privateSHA256=private)
        write(self.d/name,row)
        self.assertEqual(R.prove_pre_action_read_identity(self.d,name,"resume",102,self.j,private)["proof"],row)
        for key,value in (("actualSameReferentialRead",False),("actualNotebookStatus","ALREADY_COMMITTED"),("actualCanResume",False),
            ("actualCurrentDeskRoute",False),("actualDiskRecordMatchesExpected",False),("pid",101),("sequence",5),("sessionId",C),
            ("privateSHA256",dict(private,journal="a"*64))):
            with self.subTest(key=key):
                write(self.d/name,dict(row,**{key:value}))
                with self.assertRaises(ValueError):R.prove_pre_action_read_identity(self.d,name,"resume",102,self.j,private)
        (self.d/name).unlink()
        with self.assertRaises((ValueError,OSError)):R.prove_pre_action_read_identity(self.d,name,"resume",102,self.j,private)
    def test_records_exact_original_claim_history(self):
        self.assertEqual(R.prove_records(self.d)[3],self.hs)
    def test_wrong_original_and_other_metadata_and_history_rejected(self):
        self.j["draft"]["original"]["title"]="Wrong";self.claim=dict(self.j,sessionId=C);self.emit()
        with self.assertRaisesRegex(ValueError,"original snapshot"):R.prove_records(self.d)
        self.j["draft"]["original"]["title"]=R.ORIGINAL_TITLE;self.claim=dict(self.j,sessionId=C)
        self.after["recentSearches"]=["unexpected"];self.emit()
        with self.assertRaisesRegex(ValueError,"unrelated notebook"):R.prove_records(self.d)
        self.after["recentSearches"]=[];self.final["revisions"][0]["note"]=self.b;self.emit()
        with self.assertRaisesRegex(ValueError,"single exact original"):R.prove_records(self.d)
    def test_claim_must_never_change_content_or_sequence(self):
        self.claim=dict(self.j,sessionId=C,sequence=7);self.emit()
        with self.assertRaisesRegex(ValueError,"claimed journal"):R.prove_records(self.d)
        self.claim=dict(self.j,sessionId=C);self.claim["draft"]=dict(self.j["draft"],body="wrong");self.emit()
        with self.assertRaisesRegex(ValueError,"claimed journal"):R.prove_records(self.d)
    def test_actual_earlier_sequence_and_pid_required(self):
        self.ready["earlierSequence"]=6;write(self.d/"phase1-ready.json",self.ready)
        with self.assertRaisesRegex(ValueError,"STOPPED"):R.prove_records(self.d)
        self.emit();self.result["pid"]=101;write(self.d/"phase2-result.json",self.result)
        with self.assertRaisesRegex(ValueError,"process identity"):R.prove_records(self.d)
    def test_actual_b_journal_bytes_cannot_rewrite(self):
        (self.d/"phase2-journal-after-B.json").write_bytes(self.raw["journal"]+b" ")
        with self.assertRaisesRegex(ValueError,"raw hashes"):R.prove_records(self.d)
    def test_host_exact_stop_new_process_and_claim(self):
        self.host();p=self.verify_host();self.assertTrue(p["actualAbsentInterval"]);self.assertEqual(p["newPid"],102)
    def test_host_wrong_boot_or_old_pid_or_no_absence_rejected(self):
        self.host();p=self.d/"host-after-stop.json";x=json.loads(p.read_bytes());x["bootId"]=ident(9);write(p,x)
        with self.assertRaisesRegex(ValueError,"same guest"):self.verify_host()
        rows=self.host();rows[2]=self.row(7,101,self.hs["afterB"],self.hs["journal"])
        (self.d/"host-phase2-observations.jsonl").write_bytes(b"\n".join(map(encode,rows))+b"\n")
        with self.assertRaisesRegex(ValueError,"obsolete"):self.verify_host()
        self.host();x=json.loads(p.read_bytes());x["pid"]=101;x["processRows"]=["101 com.grapsee.notes"];write(p,x)
        with self.assertRaisesRegex(ValueError,"after-stop"):self.verify_host()
    def test_host_changed_before_stop_or_missing_b_sample_rejected(self):
        self.host();p=self.d/"host-immediately-before-stop-journal.json";p.write_bytes(self.raw["claimed"])
        with self.assertRaisesRegex(ValueError,"journal raw differs"):self.verify_host()
        rows=self.host();rows[2]=self.row(7,102,self.hs["old"],self.hs["journal"])
        (self.d/"host-phase2-observations.jsonl").write_bytes(b"\n".join(map(encode,rows))+b"\n")
        with self.assertRaisesRegex(ValueError,"original A during B"):self.verify_host()
    def test_host_never_stops_without_current_actual_marker(self):
        self.host()
        with patch.object(O,"actual_ready",return_value=None),patch.object(O,"adb") as adb:
            with self.assertRaisesRegex(ValueError,"changed before host stop"):O.stop_live("emulator-5556",BOOT,self.d)
            adb.assert_not_called()
    def test_interrupted_transport_never_counts_phase1_normal_junit(self):
        f=self.d/"phase1-test.log";status=self.d/"phase1-transport-status.txt"
        actual="INSTRUMENTATION_RESULT: shortMsg=Process crashed.\nINSTRUMENTATION_CODE: 0\n"
        f.write_text(actual);status.write_text("0\n")
        (self.d/"phase2-test.log").write_text(R.CLASS+":.\nTime: 2.0\nOK (1 test)\n")
        R.prove_transport(self.d)
        # The real am instrument may concatenate the exact requested native
        # class followed by a colon to the terminal record on the same line.
        f.write_text(R.CLASS+":"+actual);status.write_text("1\n");R.prove_transport(self.d)
        for wrong in ("com.grapsee.notes.OtherNativeTest:","prefix "," "+R.CLASS+":",R.CLASS+"::"):
            f.write_text(wrong+actual)
            with self.assertRaisesRegex(ValueError,"terminal record absent"):R.prove_transport(self.d)
        f.write_text("OK (1 test)\n")
        with self.assertRaisesRegex(ValueError,"unexpectedly succeeded"):R.prove_transport(self.d)
        f.write_text(actual);status.write_text("124\n")
        with self.assertRaisesRegex(ValueError,"timed out"):R.prove_transport(self.d)
        status.write_text("0\n");f.write_text("")
        with self.assertRaisesRegex(ValueError,"terminal record absent"):R.prove_transport(self.d)
    def test_read_only_leaf_command_one_shell_no_double_quote(self):
        from types import SimpleNamespace
        with patch.object(O,"adb",return_value=SimpleNamespace(returncode=0,stderr=b"",stdout=b"MISSING\n")) as adb:
            self.assertIsNone(O.leaf("emulator-5556","ready"));args=adb.call_args.args
            self.assertEqual(args[:3],("emulator-5556","shell","-T"))
            import shlex
            parsed=shlex.split(args[3])
            self.assertEqual(parsed[:4],["run-as","com.grapsee.notes","sh","-c"])
            self.assertEqual(len(parsed),5);self.assertIn("files/"+O.READY,parsed[4]);self.assertNotIn("/sdcard",parsed[4])
        with patch.object(O,"adb") as adb:
            with self.assertRaises(ValueError):O.leaf("emulator-5556","arbitrary")
            adb.assert_not_called()
    def test_private_ready_requires_exact_original_through_stop_and_phase2(self):
        self.host();p=self.d/"host-after-stop-ready.json";p.write_bytes(p.read_bytes()+b" ")
        with self.assertRaisesRegex(ValueError,"private STOPPED marker differs"):self.verify_host()
        self.host();p=self.d/"host-after-phase2-ready.json";p.unlink()
        with self.assertRaises(ValueError):self.verify_host()
        self.host();p=self.d/"host-initial-ready-state.json";x=json.loads(p.read_bytes());x["privateReadyPresent"]=True;write(p,x)
        with self.assertRaisesRegex(ValueError,"not absent"):self.verify_host()
        self.host();(self.d/"phase1-observer.log").write_text("ACTUAL_PRIVATE_READY_WAIT attempts=1 elapsedSeconds=0\n")
        with self.assertRaisesRegex(ValueError,"polling/terminal"):self.verify_host()
    def test_future_current_desk_ready_sidecars_exact_raw_and_real_foreground(self):
        paths=("phase2-desk-recovery-ready","phase2-desk-empty-ready")
        for name,book,journal in ((paths[0],self.hs["afterB"],self.hs["journal"]),(paths[1],self.hs["final"],None)):
            row=dict(actualRoute="DraftDesk",actualCurrentOwnerAndRead=True,actualActivityResumedAndFocused=True,
                     actualRootWindowId=8,actualRootPackage=R.PKG,actualRootBounds=[0,0,891,1980],
                     actualSamples=3,actualStableMillis=530,actualJournalSHA256=journal,
                     actualNotebookSHA256=book,actualNoOtherCheckpoint=True)
            write(self.d/(name+".json"),row)
        self.assertEqual(len(R.prove_desk_readiness(self.d,self.hs)),2)
        p=self.d/(paths[0]+".json");original=json.loads(p.read_bytes())
        for k,v in (("actualRoute","Home"),("actualCurrentOwnerAndRead",False),("actualActivityResumedAndFocused",False),
                    ("actualRootWindowId",-1),("actualRootPackage","com.example.other"),("actualRootBounds",[0,0,890,1980]),
                    ("actualSamples",1),("actualStableMillis",499),("actualStableMillis",30001),
                    ("actualJournalSHA256",None),("actualNotebookSHA256",self.hs["old"]),("actualNoOtherCheckpoint",False)):
            write(p,dict(original,**{k:v}))
            with self.assertRaises(ValueError):R.prove_desk_readiness(self.d,self.hs)
        write(p,original);q=self.d/(paths[1]+".json");last=json.loads(q.read_bytes());write(q,dict(last,actualJournalSHA256=self.hs["journal"]))
        with self.assertRaises(ValueError):R.prove_desk_readiness(self.d,self.hs)
        q.unlink()
        with self.assertRaises(ValueError):R.prove_desk_readiness(self.d,self.hs)
    def test_actual_native_log_two_pid_and_order(self):
        values=["actual phase1 fresh native Paper Light","touch home-new-note","touch editor-save","touch home-note-"+A,"touch detail-edit","touch editor-more","touch editor-recovery-status","actual phase1 stopped latest durable journal ready for host process stop",R.PHASE2[0],"touch active-recovery-later",R.PHASE2[1],"touch home-new-note","touch editor-save",R.PHASE2[2],"touch tab-more","touch paper-more-draft-desk","touch paper-draft-desk-active-review","touch active-recovery-resume",R.PHASE2[3],"touch editor-save",R.PHASE2[4]]
        lines=[f"{i+1} actual {x}" for i,x in enumerate(values)]
        (self.d/"native-stages.txt").write_text("\n".join(lines)+"\n")
        logs=[f"I/PaperActiveRecoveryNative( {101 if i<8 else 102}): {x}" for i,x in enumerate(lines)]
        p=self.d/"native-logcat.txt";p.write_text("\n".join(logs)+"\n")
        self.assertEqual(R.prove_native(self.d,"Light",self.ready,self.result)["newPid"],102)
        p.write_text("\n".join(x.replace(" 102)"," 101)") for x in logs)+"\n")
        with self.assertRaisesRegex(ValueError,"ownership differs"):R.prove_native(self.d,"Light",self.ready,self.result)

if __name__=="__main__":unittest.main()
