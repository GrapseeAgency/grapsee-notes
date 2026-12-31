"""Synthetic parser-unit fixtures only. No native verification credit."""
import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

SPEC = importlib.util.spec_from_file_location("paper_android_integrity_receipt", Path(__file__).with_name("paper-android-integrity-receipt.py"))
R = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(R)


class IntegrityReceiptTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="synthetic-integrity-parser-")
        self.root = Path(self.tmp.name)
        self.sha = "a" * 40
        self.write("build-proof.txt", "b"*64+"  android/app/build/outputs/apk/debug/app-debug.apk\n"+"c"*64+"  android/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk\nsha="+self.sha+"\n")
        self.write("build.log", "synthetic parser fixture\nBUILD SUCCESSFUL in 1s\n")
        self.write("host-test-proof.json", json.dumps(dict(tests=2, failures=0, errors=0, skipped=0, suites=1)))
        self.write("host-results/TEST-synthetic.xml", '<testsuite tests="2" failures="0" errors="0" skipped="0"/>')
        self.write("image-source.properties", "AndroidVersion.ApiLevel=35\nSystemImage.Abi=x86_64\nSystemImage.TagId=google_apis\n")
        self.write("emulator-acceleration.txt", "KVM (version 12) is installed and usable.\n")
        self.write("emulator-version.txt", "Android emulator version 35.1.0\n")
        for i, label in enumerate(R.CASES, 1):
            self.case(label, i)

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, rel, content):
        path = self.root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")

    def case(self, label, index):
        theme, method = R.CASES[label]
        base = f"raw/{label}/"
        boot = f"00000000-0000-4000-8000-{index:012x}"
        pid = str(12300+index)
        fields = dict(avd="paper-android-integrity-"+label, serial="emulator-5556", pid=pid, bootId=boot,
                      sdk="35", boot="1", size="Override size: 891x1980", density="Override density: 360",
                      font="1.0", fingerprint="google/sdk_gphone64_x86_64", night="Night mode: "+("yes" if theme=="Dark" else "no"))
        read = "".join(f"{k}={v}\n" for k,v in fields.items())
        self.write(base+"preflight.txt", read)
        self.write(base+"postflight.txt", read)
        self.write(base+"instrument-request.txt", f"method={method}\ntheme={theme}\n")
        self.write(base+"preinstall-packages.txt", "")
        for action, pkg in (("app","com.grapsee.notes"),("test","com.grapsee.notes.test")):
            self.write(base+f"install-{action}.txt", "Performing Streamed Install\nSuccess\n")
            self.write(base+f"{action}-path.txt", f"package:/data/app/~~abc/{pkg}-xyz/base.apk\n")
        for timing in ("before","after-teardown"):
            self.write(base+f"adb-devices-{timing}.txt", "List of devices attached\n\n")
        focus = "  mCurrentFocus=Window{5d63ca3 u0 com.google.android.apps.nexuslauncher/com.google.android.apps.nexuslauncher.NexusLauncherActivity}"
        self.write(base+"launcher-focus.txt", "".join(phase+" "+focus+"\n" for phase in ("before-viewport","after-install") for _ in range(3)))
        self.write(base+"teardown.txt", f"avd={fields['avd']}\npid={pid}\nbootId={boot}\nprocessExited=true\nserialAbsent=true\navdDeleteSucceeded=true\navdDirectoryAbsent=true\navdIniAbsent=true\n")
        self.write(base+"avd-delete.txt", "")
        self.write(base+"instrument-status.txt", "0\n")
        self.write(base+"test.log", method.split("#")[0]+":.\n\nTime: 2.1\n\nOK (1 test)\n\n")
        if label=="storage":
            self.write(base+"native-logcat.txt", "--------- beginning of main\nI/PaperStorageIntegrity( 4789): actual-sdk=35 notebook-bytes=600001 write-ms=13 read-ms=8 exact-roundtrip+export+corruption-rollback+draft+symlink=PASS\n")
        else:
            wanted=R.EDITOR_PROOF if label.endswith("-editor-owner") else [*R.HOME_PROOF[:-1],
                "actual Bin modal paper-bin-restore-confirm widthDp=48.0 heightDp=48.0 visibleBounds=108.0x108.0 semanticSize=108x108",
                "actual Bin modal paper-bin-restore-cancel widthDp=48.0 heightDp=48.0 visibleBounds=108.0x108.0 semanticSize=108x108",
                "one actual confirmed Bin Restore touch after both genuine full48 actions",R.HOME_PROOF[-1]]
            lines=[f"{100+i*2} actual {value}" for i,value in enumerate(["touch synthetic parser fixture",*wanted])]
            self.write(base+"native-stages.txt", "\n".join(lines)+"\n")
            self.write(base+"native-logcat.txt", "--------- beginning of main\n"+"\n".join("I/PaperDraftExitOwner( 4789): "+v for v in lines)+"\n")

    def test_complete_structure_and_exact_hashes(self):
        result=R.seal(self.root,self.sha)
        self.assertTrue(result["gatePassed"],result["errors"])
        self.assertEqual(5,len(result["cases"]))
        self.assertEqual(5,len({x["guest"]["bootId"] for x in result["cases"].values()}))
        self.assertIn("raw/Light-editor-owner/native-stages.txt",result["rawFileSHA256"])

    def test_wrapper_exit_zero_without_actual_test_ok_rejected(self):
        self.write("raw/Dark-editor-owner/test.log", R.OWNER+":.\n")
        result=R.seal(self.root,self.sha);self.assertFalse(result["gatePassed"]);self.assertFalse(result["cases"]["Dark-editor-owner"]["passed"])

    def test_raw_file_logcat_identity_required(self):
        name="raw/Light-home-owner/native-stages.txt"
        self.write(name,(self.root/name).read_text().replace("100 actual","101 actual"))
        self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])

    def test_missing_ordered_real_stale_proof_rejected_even_if_log_matches(self):
        base="raw/Dark-home-owner/"
        p=self.root/(base+"native-stages.txt")
        lines=p.read_text().splitlines()
        del lines[2]
        self.write(base+"native-stages.txt","\n".join(lines)+"\n")
        self.write(base+"native-logcat.txt","\n".join("I/PaperDraftExitOwner( 4789): "+v for v in lines)+"\n")
        self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])

    def test_old_nine_home_proofs_without_two_actual_openers_rejected(self):
        base="raw/Light-home-owner/";p=self.root/(base+"native-stages.txt")
        lines=[line for line in p.read_text().splitlines() if R.HOME_OPENER not in line]
        self.assertEqual(9,sum(R.HOME_REJECT in line for line in lines))
        self.write(base+"native-stages.txt","\n".join(lines)+"\n")
        self.write(base+"native-logcat.txt","\n".join("I/PaperDraftExitOwner( 4789): "+v for v in lines)+"\n")
        self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])
    def test_actual_bin_full_targets_and_single_touch_required(self):
        base="raw/Light-home-owner/"
        p=self.root/(base+"native-stages.txt");original=p.read_text()
        for altered in (original.replace("heightDp=48.0 visibleBounds=108.0x108.0","heightDp=40.0 visibleBounds=108.0x90.0",1),
                        original.replace("visibleBounds=108.0x108.0 semanticSize=108x108","visibleBounds=108.0x107.0 semanticSize=108x108",1),
                        "\n".join(line for line in original.splitlines() if "one actual confirmed Bin Restore" not in line)+"\n"):
            self.write(base+"native-stages.txt",altered)
            self.write(base+"native-logcat.txt","\n".join("I/PaperDraftExitOwner( 4789): "+line for line in altered.splitlines())+"\n")
            self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])

    def test_wrong_process_or_timing_rejected(self):
        name="raw/Light-editor-owner/native-logcat.txt";text=(self.root/name).read_text()
        self.write(name,text.replace("4789","4790",1))
        self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])

    def test_no_postboot_substitute_or_reused_guest(self):
        base="raw/Dark-home-owner/"
        boot="00000000-0000-4000-8000-000000000004"
        for filename in ("preflight.txt","postflight.txt","teardown.txt"):
            p=self.root/(base+filename);self.write(base+filename,p.read_text().replace(boot,"00000000-0000-4000-8000-000000000001"))
        self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])

    def test_real_teardown_and_package_absence_required(self):
        self.write("raw/storage/adb-devices-after-teardown.txt","List of devices attached\nemulator-5556 device\n")
        self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])
        self.write("raw/storage/adb-devices-after-teardown.txt","List of devices attached\n")
        self.write("raw/storage/preinstall-packages.txt","package:com.grapsee.notes\n")
        self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])

    def test_actual_avd_deletion_required_beyond_pid_and_serial(self):
        name="raw/storage/teardown.txt";text=(self.root/name).read_text()
        self.write(name,text.replace("avdIniAbsent=true\n",""))
        self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])
        self.write(name,text)
        (self.root/"raw/storage/avd-delete.txt").unlink()
        self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])

    def test_raw_host_suite_xml_required_and_recounted(self):
        name="host-results/TEST-synthetic.xml"
        self.write(name,'<testsuite tests="3" failures="0" errors="0" skipped="0"/>')
        self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])
        (self.root/name).unlink()
        self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])

    def test_private_storage_actual_log_is_unique_and_large(self):
        name="raw/storage/native-logcat.txt";text=(self.root/name).read_text()
        self.write(name,text.replace("600001","499999"))
        self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])
        self.write(name,text+text)
        self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])

    def test_wrong_theme_or_host_test_skipped_fail_closed(self):
        name="raw/Dark-editor-owner/postflight.txt";text=(self.root/name).read_text()
        self.write(name,text.replace("Night mode: yes","Night mode: no"))
        self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])
        self.write(name,text)
        self.write("host-test-proof.json",json.dumps(dict(tests=2,failures=0,errors=0,skipped=1,suites=1)))
        self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])


if __name__=="__main__":
    unittest.main()
