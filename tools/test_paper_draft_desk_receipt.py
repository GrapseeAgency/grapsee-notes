"""Synthetic verifier-only regression fixtures. Not actual native evidence."""
import hashlib,json,tempfile,unittest
from pathlib import Path
import paper_draft_desk_receipt as r
from paper_draft_desk_observer import info,process_iphone,read_android_path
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

    def test_initial_iphone_container_timeout_only_exact_read_two_retries(self):
        import subprocess
        import paper_draft_desk_observer as o
        guest="ABCDEF01-0000-4000-8000-000000000001"
        cmd=["xcrun","simctl","get_app_container",guest,o.PKG,"data"]
        timeout=lambda:subprocess.TimeoutExpired(cmd,45)
        observation=({"draft":None,"media":None,"notebook":b"synthetic only"},12,[],False)
        probe=o.InitialIPhoneContainerProbe()
        with patch.object(o,"snapshot",side_effect=[timeout(),None,timeout(),observation]) as mocked, patch("sys.stderr") as diagnostics:
            self.assertIs(probe.read(guest),o.INITIAL_CONTAINER_RETRY)
            self.assertIsNone(probe.read(guest))
            self.assertIs(probe.read(guest),o.INITIAL_CONTAINER_RETRY)
            self.assertEqual(probe.read(guest),observation)
            self.assertEqual(probe.timeouts,2)
            self.assertEqual(mocked.call_count,4)
            self.assertTrue(all(call.args==("iphone",guest) and call.kwargs=={"iphone_container_timeout":45} for call in mocked.call_args_list))
            self.assertTrue(diagnostics.write.called)
        with patch.object(o,"snapshot",side_effect=timeout()), patch("sys.stderr"):
            with self.assertRaises(subprocess.TimeoutExpired):probe.read(guest)
        with patch.object(o,"snapshot",side_effect=subprocess.TimeoutExpired(["xcrun","simctl","spawn",guest,"launchctl","list"],10)):
            with self.assertRaises(subprocess.TimeoutExpired):o.InitialIPhoneContainerProbe().read(guest)
        with patch.object(o,"command",side_effect=subprocess.TimeoutExpired(cmd,10)) as called:
            with self.assertRaises(subprocess.TimeoutExpired):o.snapshot("iphone",guest)
            called.assert_called_once_with(cmd,timeout=10,allow_failure=True)
        with patch.object(o,"command",side_effect=timeout()) as called:
            with self.assertRaises(subprocess.TimeoutExpired):o.snapshot("iphone",guest,iphone_container_timeout=45)
            called.assert_called_once_with(cmd,timeout=45,allow_failure=True)

    def test_android_real_shell_quoting_local_fixture_only(self):
        # Execute the exact generated final remote sh -c argument locally on
        # only our synthetic temporary leaf. This is not an adb/device test.
        import shlex,subprocess
        files=self.d/"files";files.mkdir()
        leaf=files/"notes-v1.json"
        calls=[]
        def simulated_transport(args,**kwargs):
            self.assertEqual(args[:5],["adb","-s","emulator-5556","shell","-T"])
            self.assertEqual(len(args),6);self.assertEqual(kwargs,{"allow_failure":True})
            remote=shlex.split(args[5]);self.assertEqual(remote[:4],["run-as","com.grapsee.notes","sh","-c"])
            self.assertEqual(len(remote),5);calls.append(remote[-1])
            return subprocess.run(["sh","-c",remote[-1]],cwd=self.d,stdout=subprocess.PIPE,stderr=subprocess.PIPE)
        with patch("paper_draft_desk_observer.command",side_effect=simulated_transport):
            self.assertIsNone(read_android_path("emulator-5556","files/notes-v1.json"))
            source=b'{\r\n"Unicode": "\xe0\xa6\xac", "value": "\\u0000"}\n'
            leaf.write_bytes(source)
            self.assertEqual(read_android_path("emulator-5556","files/notes-v1.json"),source)
            leaf.unlink();leaf.symlink_to(self.d/"missing")
            with self.assertRaisesRegex(RuntimeError,"status=23"):
                read_android_path("emulator-5556","files/notes-v1.json")
            leaf.unlink();leaf.mkdir()
            with self.assertRaisesRegex(RuntimeError,"status=24"):
                read_android_path("emulator-5556","files/notes-v1.json")
            with self.assertRaisesRegex(ValueError,"Not an authorized synthetic leaf"):
                read_android_path("emulator-5556","files/../other.json")
        self.assertEqual(len(calls),4);self.assertTrue(all(call==calls[0] for call in calls))
        # The former ADB per-argument extra quoting passes the literal
        # already-quoted script to sh -c, not executable shell source.
        old=subprocess.run(["sh","-c",shlex.quote(calls[0])],cwd=self.d,stdout=subprocess.PIPE,stderr=subprocess.PIPE)
        self.assertNotEqual(old.returncode,0);self.assertEqual(old.stdout,b"")
    def test_android_remote_status_stderr_and_marker_fail_closed(self):
        for status,stderr,stdout in ((17,b"",b"MISSING\n"),(0,b"unexpected shell warning",b"MISSING\n"),(0,b"",b"'MISSING\n'"),(0,b"",b"PRESENT\n")):
            with patch("paper_draft_desk_observer.command",return_value=SimpleNamespace(returncode=status,stderr=stderr,stdout=stdout)):
                with self.assertRaises((RuntimeError,ValueError)):
                    read_android_path("emulator-5556","files/notes-v1.json")

    def synthetic_retry(self):
        # Parser fixtures only: no claim that a guest or external ANR ran.
        pre=dict(avd="paper-android-draft-desk-Light",serial="emulator-5556",pid="321",bootId="aaaaaaaa-0000-4000-8000-000000000001",sdk="35",boot="1")
        old=dict(pre,pid="123",bootId="aaaaaaaa-0000-4000-8000-000000000002")
        def field_file(p,vals):p.write_text("".join(f"{k}={v}\n" for k,v in vals.items()))
        field_file(self.d/"boot-identity.txt",pre);(self.d/"preflight-attempt.txt").write_text("2\n")
        first=self.d/"retry-first";first.mkdir(exist_ok=True);field_file(first/"boot-identity.txt",old)
        for name in ("adb-devices-before.txt","adb-devices-after-teardown.txt"):(first/name).write_text("List of devices attached\n\n")
        (first/"emulator.log").write_text("INFO | androidboot.qemu.avd_name="+old["avd"]+"\n")
        focus="  mCurrentFocus=Window{123 u0 Application Not Responding: com.google.android.apps.nexuslauncher}"
        (first/"launcher-focus.txt").write_text("".join("before-viewport "+focus+"\n" for _ in range(3)))
        (first/"retry-window.txt").write_text("Application at fault: ActivityRecord{123 u0 com.google.android.apps.nexuslauncher/.NexusLauncherActivity\n"+focus+"\n")
        (first/"retry-last-anr.txt").write_text(r.LAUNCHER_ANR_REASON+"\ntopResumedActivity=ActivityRecord{123 u0 com.google.android.apps.nexuslauncher/.NexusLauncherActivity\n")
        (first/"retry-packages.txt").write_text("package:com.google.android.apps.nexuslauncher\npackage:com.android.systemui\n")
        (first/"avd-delete.txt").write_text("")
        field_file(first/"teardown.txt",dict(avd=old["avd"],pid=old["pid"],bootId=old["bootId"],processExited="true",serialAbsent="true",avdDeleteSucceeded="true",avdDirectoryAbsent="true",avdIniAbsent="true"))
        return pre,old,first
    def test_external_launcher_retry_requires_exact_old_guest(self):
        pre,old,first=self.synthetic_retry();receipt=r.verify_desk_external_retry(self.d,pre)
        self.assertEqual(receipt["firstBootId"],old["bootId"]);self.assertEqual(receipt["replacementBootId"],pre["bootId"]);self.assertEqual(receipt["attempts"],2)
        for name,oldval,newval in (
            ("boot-identity.txt",old["bootId"],pre["bootId"]),
            ("launcher-focus.txt","before-viewport ","after-install "),
            ("retry-window.txt","Application at fault:","Other service:"),
            ("retry-last-anr.txt",r.LAUNCHER_ANR_REASON,"Unknown reason"),
            ("retry-packages.txt","package:com.android.systemui","package:com.grapsee.notes"),
            ("retry-packages.txt","package:com.android.systemui","package:com.grapsee.notes.test"),
            ("adb-devices-after-teardown.txt","List of devices attached","List of devices attached\nemulator-5556 device"),
            ("teardown.txt","avdIniAbsent=true","avdIniAbsent=false"),
            ("emulator.log",old["avd"],"wrong-avd"),
        ):
            with self.subTest(name=name,newval=newval):
                p=first/name;data=p.read_text();p.write_text(data.replace(oldval,newval))
                try:
                    with self.assertRaises(ValueError):r.verify_desk_external_retry(self.d,pre)
                finally:p.write_text(data)
        (first/"test.log").write_text("unallowed synthetic instrumentation")
        with self.assertRaises(ValueError):r.verify_desk_external_retry(self.d,pre)
        (first/"test.log").unlink();(self.d/"preflight-attempt.txt").write_text("3\n")
        with self.assertRaises(ValueError):r.verify_desk_external_retry(self.d,pre)
    def test_normal_attempt_and_partial_or_changed_boot_reject(self):
        import shutil
        pre,old,first=self.synthetic_retry();shutil.rmtree(first)
        (self.d/"preflight-attempt.txt").write_text("1\n")
        self.assertIsNone(r.verify_desk_external_retry(self.d,pre))
        with self.assertRaises(ValueError):r.verify_desk_external_retry(self.d,dict(pre,bootId=old["bootId"]))
        (self.d/"preflight-attempt.txt").write_text("2\n")
        with self.assertRaises(ValueError):r.verify_desk_external_retry(self.d,pre)
        (self.d/"preflight-attempt.txt").unlink()
        with self.assertRaises(ValueError):r.verify_desk_external_retry(self.d,pre)

    def test_iphone_refresh_reentry_actual_order_and_truthful_loading_observation(self):
        stem="diagnostic-paper-draft-desk-refresh-reentry-proof"
        leaf=self.d/"synthetic-refresh-reentry.txt"
        self.put("manifest.json",[{"attachments":[{"suggestedHumanReadableName":stem,"exportedFileName":leaf.name}]}])
        value="refreshStarted=1\nrefreshReturned=2\nbackReturned=3\nreentered=4\nactualLoadingObserved=false\nactualMoreReturned=true\nactualSameSavedContentAndPrivacy=true\n"
        leaf.write_text(value)
        result=r.verify_iphone_refresh_reentry(self.d);self.assertFalse(result["actualLoadingObserved"]);self.assertFalse(result["actualWorkerCancellationClaimed"])
        leaf.write_text(value.replace("actualLoadingObserved=false","actualLoadingObserved=true"));self.assertTrue(r.verify_iphone_refresh_reentry(self.d)["actualLoadingObserved"])
        for a,b in (("backReturned=3","backReturned=0.5"),("actualMoreReturned=true","actualMoreReturned=false"),("actualLoadingObserved=false","actualLoadingObserved=unknown")):
            leaf.write_text(value.replace(a,b))
            with self.assertRaises(ValueError):r.verify_iphone_refresh_reentry(self.d)
    def synthetic_rendered_actions(self):
        did="aaaaaaaa-0000-4000-8000-000000000002";checkpoint=b"synthetic-only raw draft"
        self.put("diagnostic-draft-desk-rendered-actions.json",dict(actualOldResumeNodeId=10,actualOldTileNodeId=11,actualNewResumeNodeId=12,actualNewTileNodeId=13,actualReadChanged=True))
        for label in ("before-refresh","fresh-before-old-actions","after-old-resume","after-old-tile"):
            self.put(f"diagnostic-draft-desk-rendered-{label}.json",dict(actualRoute="DraftDesk",actualSameReadReference=True,actualReadIdentity=100 if label=="before-refresh" else 200,actualEditorOpen=False,actualDraftId=did,actualCanResume=True,actualPreview=False,actualCheckpointSHA256=r.digest(checkpoint)))
            (self.d/f"diagnostic-draft-desk-rendered-{label}-checkpoint.json").write_bytes(checkpoint)
        self.put("diagnostic-draft-desk-rendered-config.json",dict(actualOldPrivacyNodeId=25,actualNewPrivacyNodeId=35,actualConfigChanged=True,actualFreshConfigRetained=True,actualPreview=False,actualPreferencePresent=False,actualCheckpointSHA256=r.digest(checkpoint)))
        (self.d/"diagnostic-draft-desk-rendered-after-old-privacy-checkpoint.json").write_bytes(checkpoint)
        return did,checkpoint
    def test_rendered_distinct_actual_action_incarnations(self):
        did,c=self.synthetic_rendered_actions();proof=r.prove_rendered_desk_actions(self.d,c,did)
        self.assertEqual(proof["actions"]["actualNewResumeNodeId"],12)
        self.assertFalse(proof["config"]["actualPreview"])
    def test_rendered_rejects_stale_node_read_editor_and_privacy_mutation(self):
        for file,key,value in (
            ("actions","actualNewResumeNodeId",10),("actions","actualReadChanged",False),
            ("after-old-resume","actualEditorOpen",True),("after-old-tile","actualReadIdentity",201),
            ("fresh-before-old-actions","actualRoute","Home"),("after-old-tile","actualPreview",True),
            ("config","actualNewPrivacyNodeId",25),("config","actualFreshConfigRetained",False),("config","actualPreferencePresent",True),
        ):
            with self.subTest(file=file,key=key):
                did,c=self.synthetic_rendered_actions();name=f"diagnostic-draft-desk-rendered-{file}.json";row=json.loads((self.d/name).read_text());row[key]=value;self.put(name,row)
                with self.assertRaises(ValueError):r.prove_rendered_desk_actions(self.d,c,did)
        did,c=self.synthetic_rendered_actions();(self.d/"diagnostic-draft-desk-rendered-after-old-tile-checkpoint.json").write_bytes(b"changed")
        with self.assertRaises(ValueError):r.prove_rendered_desk_actions(self.d,c,did)

if __name__=="__main__":unittest.main()
