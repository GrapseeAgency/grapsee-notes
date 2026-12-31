"""Synthetic verifier-only regression fixtures. Not actual native evidence."""
import hashlib,json,tempfile,unittest
from pathlib import Path
import paper_draft_desk_receipt as r
from paper_draft_desk_observer import info,process_iphone
from unittest.mock import patch
from types import SimpleNamespace
import struct,zlib

class DeskReceiptTests(unittest.TestCase):
    def setUp(self): self.temp=tempfile.TemporaryDirectory();self.d=Path(self.temp.name)
    def tearDown(self):self.temp.cleanup()
    def put(self,name,value): (self.d/name).write_text(json.dumps(value,ensure_ascii=False))
    def sample_observed(self,platform="iphone"):
        c=b'{"draft":"test-only-synthetic-parser-fixture"}'
        final=b'{"notes":[]}'
        h=info(c);guest="ABCDEF01-0000-4000-8000-000000000001" if platform=="iphone" else "emulator-5556"
        rows=[]
        for i,(pid,preview) in enumerate(((100,True),(100,True),(None,True),(101,True),(101,False))):
            process=[] if pid is None else [f"{pid}\t0\tUIKitApplication:com.grapsee.notes[9ab][rb-legacy]"]
            rows.append(dict(guest=guest,monotonicNs=i+100,private={"draft":h,"notebook":None,"media":None},pid=pid,processRows=process,preview=preview))
        (self.d/"host-checkpoint-draft.json").write_bytes(c)
        (self.d/"host-after-notebook.json").write_bytes(final)
        self.put("host-after.json",dict(guest=guest,private={"draft":None,"media":None,"notebook":info(final)},preview=False))
        self.write_rows(rows)
        return c,final,guest,rows
    def write_rows(self,rows):(self.d/"host-observations.jsonl").write_text("".join(json.dumps(x)+"\n" for x in rows))
    def test_real_observer_predicate_accepts_synthetic_only(self):
        c,f,g,_=self.sample_observed()
        self.assertEqual(r.prove_observation(self.d,g,"iphone",c,f)["process"],dict(firstPID=100,relaunchedPID=101,terminationObserved=True))
    def test_missing_absence_or_same_pid_rejects(self):
        c,f,g,rows=self.sample_observed()
        rows.pop(2);self.write_rows(rows)
        with self.assertRaises(ValueError):r.prove_observation(self.d,g,"iphone",c,f)
        c,f,g,rows=self.sample_observed()
        for x in rows[3:]:x["pid"]=100;x["processRows"]=["100\t0\tUIKitApplication:com.grapsee.notes[9ab][rb-legacy]"]
        self.write_rows(rows)
        with self.assertRaises(ValueError):r.prove_observation(self.d,g,"iphone",c,f)
    def test_private_rollback_or_preview_missing_rejects(self):
        c,f,g,rows=self.sample_observed()
        rows[2]["private"]["draft"]="f"*64;self.write_rows(rows)
        with self.assertRaises(ValueError):r.prove_observation(self.d,g,"iphone",c,f)
        c,f,g,rows=self.sample_observed()
        rows[-1]["preview"]=True;self.write_rows(rows)
        with self.assertRaises(ValueError):r.prove_observation(self.d,g,"iphone",c,f)
    def test_wrong_guest_and_unrequested_media_reject(self):
        c,f,g,rows=self.sample_observed(platform="android")
        rows[2]["guest"]="emulator-5558";self.write_rows(rows)
        with self.assertRaises(ValueError):r.prove_observation(self.d,g,"android",c,f)
        c,f,g,rows=self.sample_observed(platform="android")
        rows[1]["private"]["media"]="f"*64;self.write_rows(rows)
        with self.assertRaises(ValueError):r.prove_observation(self.d,g,"android",c,f)
    def test_exact_apple_attachment_and_ambiguous_diagnostic_reject(self):
        stem="diagnostic-paper-draft-desk-empty"
        name=stem+"_0_AAAAAAAA-0000-4000-8000-000000000000.png"
        self.put("manifest.json",[{"attachments":[{"suggestedHumanReadableName":name,"exportedFileName":"a.png"},{"suggestedHumanReadableName":stem+"-hierarchy_0_AAAAAAAA-0000-4000-8000-000000000000.txt","exportedFileName":"b.txt"}]}])
        self.assertEqual(r.attachment(self.d,stem,".png").name,"a.png")
        self.put("manifest.json",[{"attachments":[{"suggestedHumanReadableName":stem+"_bad", "exportedFileName":"a.png"}]}])
        with self.assertRaises(ValueError):r.attachment(self.d,stem,".png")
        self.put("manifest.json",[{"attachments":[{"suggestedHumanReadableName":name,"exportedFileName":"a.png"}]*2}])
        with self.assertRaises(ValueError):r.attachment(self.d,stem,".png")
    def test_native_log_only_proof_requires_exact_file_and_order(self):
        messages=r.MILESTONES+["touch "+x for x in ["paper-draft-desk-tile","paper-draft-desk-resume","editor-save-draft","editor-save","paper-draft-desk-privacy-toggle","paper-draft-desk-privacy-toggle"]]
        lines=[f"{100+i} actual {m}" for i,m in enumerate(messages)]
        (self.d/"native-stages.txt").write_text("\n".join(lines)+"\n")
        def logs(lines):(self.d/"native-logcat.txt").write_text("\n".join("I/PaperDraftDeskNative( 13): "+x for x in lines)+"\n")
        logs(lines);self.assertEqual(r.actual_android_stages(self.d)["pid"],13)
        logs(lines[:-1])
        with self.assertRaises(ValueError):r.actual_android_stages(self.d)
    def test_canonical_equivalent_unicode_not_same_source(self):
        r.exact_written(dict(title=r.TITLE,body=r.BODY,attachments=[]))
        import unicodedata
        with self.assertRaises(ValueError):r.exact_written(dict(title=unicodedata.normalize("NFC",r.TITLE),body=r.BODY,attachments=[]))
    def test_exact_process_filter_not_other_bundle(self):
        raw=b"PID\tStatus\tLabel\n123\t0\tUIKitApplication:com.grapsee.notes[abc][rb-legacy]\n456\t0\tUIKitApplication:com.grapsee.notes.test[abc]\n"
        with patch("paper_draft_desk_observer.command",return_value=SimpleNamespace(stdout=raw)):
            self.assertEqual(process_iphone("synthetic"),(123,["123\t0\tUIKitApplication:com.grapsee.notes[abc][rb-legacy]"]))

if __name__=="__main__":unittest.main()
