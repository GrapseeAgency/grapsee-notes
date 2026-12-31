"""Synthetic parser fixtures only; never genuine native evidence."""
import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

SPEC=importlib.util.spec_from_file_location("route_owner",Path(__file__).with_name("paper-android-route-owner-receipt.py"))
R=importlib.util.module_from_spec(SPEC);SPEC.loader.exec_module(R)

class RouteOwnerReceiptTest(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory(prefix="synthetic-route-owner-parser-");self.root=Path(self.tmp.name);self.sha="a"*40
        self.write("build-proof.txt","b"*64+"  android/app/build/outputs/apk/debug/app-debug.apk\n"+"c"*64+"  android/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk\nsha="+self.sha+"\n")
        self.write("build.log","synthetic parser fixture\nBUILD SUCCESSFUL in 1s\n")
        self.write("host-test-proof.json",json.dumps(dict(tests=2,failures=0,errors=0,skipped=0,suites=1)))
        self.write("host-results/TEST-synthetic.xml",'<testsuite tests="2" failures="0" errors="0" skipped="0"/>')
        self.write("image-source.properties","AndroidVersion.ApiLevel=35\nSystemImage.Abi=x86_64\nSystemImage.TagId=google_apis\n")
        self.write("emulator-acceleration.txt","KVM is usable\n")
        self.write("emulator-version.txt","Android emulator version 35.1.0\n")
        for i,label in enumerate(R.CASES,1):self.case(label,i)
    def tearDown(self):self.tmp.cleanup()
    def write(self,rel,content):
        p=self.root/rel;p.parent.mkdir(parents=True,exist_ok=True);p.write_text(content,encoding="utf-8")
    def log(self,label,lines):
        base=f"raw/{label}/"
        self.write(base+"native-stages.txt","\n".join(lines)+"\n")
        self.write(base+"native-logcat.txt","--------- beginning of main\n"+"\n".join("I/PaperDraftExitOwner( 4789): "+x for x in lines)+"\n")
    def case(self,label,index):
        theme,method=R.CASES[label];base=f"raw/{label}/"
        boot=f"00000000-0000-4000-8000-{index:012x}";pid=str(12300+index)
        fields=dict(avd="paper-android-route-owner-"+label,serial="emulator-5556",pid=pid,bootId=boot,
                    sdk="35",boot="1",size="Override size: 891x1980",density="Override density: 360",font="1.0",
                    fingerprint="google/sdk_gphone64_x86_64",night="Night mode: "+("yes" if theme=="Dark" else "no"))
        read="".join(f"{k}={v}\n" for k,v in fields.items())
        for phase in ("preflight","postflight"):self.write(base+phase+".txt",read)
        self.write(base+"instrument-request.txt",f"method={method}\ntheme={theme}\n")
        self.write(base+"preinstall-packages.txt","")
        for name,pkg in (("app","com.grapsee.notes"),("test","com.grapsee.notes.test")):
            self.write(base+f"install-{name}.txt","Success\n")
            self.write(base+f"{name}-path.txt",f"package:/data/app/~~synthetic/{pkg}-xyz/base.apk\n")
        for phase in ("before","after-teardown"):self.write(base+f"adb-devices-{phase}.txt","List of devices attached\n\n")
        focus="  mCurrentFocus=Window{5d63ca3 u0 com.google.android.apps.nexuslauncher/com.google.android.apps.nexuslauncher.NexusLauncherActivity}"
        self.write(base+"launcher-focus.txt","".join(phase+" "+focus+"\n" for phase in ("before-viewport","after-install") for _ in range(3)))
        self.write(base+"teardown.txt",f"avd={fields['avd']}\npid={pid}\nbootId={boot}\nprocessExited=true\nserialAbsent=true\navdDeleteSucceeded=true\navdDirectoryAbsent=true\navdIniAbsent=true\n")
        self.write(base+"avd-delete.txt","")
        self.write(base+"instrument-status.txt","0\n")
        self.write(base+"test.log",method.split("#")[0]+":.\n\nTime: 2.1\n\nOK (1 test)\n\n")
        self.log(label,[f"{100+i//2} actual {line}" for i,line in enumerate(R.proof_sequence(label))])
    def stages(self,label):
        return (self.root/f"raw/{label}/native-stages.txt").read_text().splitlines()
    def test_complete_distinct_six_and_hashes(self):
        report=R.seal(self.root,self.sha);self.assertTrue(report["gatePassed"],report["errors"])
        self.assertEqual(report["partition"],"route-owner");self.assertEqual(len(report["cases"]),6)
        self.assertEqual(len({x["guest"]["bootId"] for x in report["cases"].values()}),6)
        self.assertIn("raw/Light-legacy-reader/native-stages.txt",report["rawFileSHA256"])
    def test_search_current_projection_marker_required(self):
        label="Dark-paper-search-collections";self.log(label,[x for x in self.stages(label) if R.FILTERED not in x])
        self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])
    def test_wrong_theme_family_and_route_order_rejected(self):
        label="Light-paper-folder-reader";lines=self.stages(label)
        changed=[x.replace("theme Light family paper","theme Dark family legacy") for x in lines]
        self.log(label,changed);self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])
        self.log(label,[x.replace(R.FOLDER_OPENER,R.READER_OPENER) for x in lines]);self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])
    def test_missing_history_and_extra_stale_marker_rejected(self):
        label="Dark-legacy-reader";lines=self.stages(label)
        self.log(label,[x for x in lines if R.REMOVED not in x]);self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])
        self.log(label,lines+[lines[-1]]);self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])
    def test_real_result_and_identical_native_trace_required(self):
        label="Light-legacy-reader";self.write(f"raw/{label}/test.log",R.OWNER+":.\n")
        self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])
        self.case(label,list(R.CASES).index(label)+1);p=self.root/f"raw/{label}/native-logcat.txt"
        self.write(f"raw/{label}/native-logcat.txt",p.read_text().replace("4789","4790",1));self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])
    def test_original_five_partition_not_substitute(self):
        self.write("raw/Light-paper-folder-reader/instrument-request.txt",f"method={R.OWNER}#testRealHomeDeleteOwnerAcrossCancelAndNavigation\ntheme=Light\n")
        self.assertFalse(R.seal(self.root,self.sha)["gatePassed"])

if __name__=="__main__":unittest.main()
