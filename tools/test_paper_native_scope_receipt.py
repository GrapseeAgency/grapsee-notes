#!/usr/bin/env python3
"""Unit regressions for receipt linkage only; these synthetic PNGs and log
sentinels are never native evidence, workflow artifact inputs, or captures.
"""
import importlib.util,json,pathlib,struct,subprocess,sys,tempfile,unittest,zlib

TOOL=pathlib.Path(__file__).with_name("paper-native-scope-receipt.py")
def chunk(tag,data):
    return struct.pack(">I",len(data))+tag+data+struct.pack(">I",zlib.crc32(tag+data)&0xffffffff)
def synthetic_png(red):
    return bytes.fromhex("89504e470d0a1a0a")+chunk(b"IHDR",struct.pack(">IIBBBBB",1,2,8,6,0,0,0))+chunk(b"IDAT",zlib.compress(bytes((0,red,0,0,255))*2))+chunk(b"IEND",b"")

class ReceiptJourneyProofTests(unittest.TestCase):
    def run_fixture(self,mode):
        with tempfile.TemporaryDirectory(prefix="synthetic-receipt-unit-test-") as tmp:
            root=pathlib.Path(tmp)
            commit="0"*40
            registry={"batches":{"C":{"ids":["25"]}},"nativeJourneys":{"C":[{"case":"share","screens":["25"],"proof":"share-functional","requiresExportBytes":mode=="invalid"}]},
                "records":[{"id":"25","orientation":"portrait","referenceDimensions":[1,2],
                    "lightAndDark":{theme:{"sha256":"SYNTHETIC_UNIT_TEST_ONLY","reference":"fixture-"+theme+".png"} for theme in ("Light","Dark")}}]}
            reg=root/"registry.json";reg.write_text(json.dumps(registry))
            build=root/"build.txt";build.write_text("SYNTHETIC UNIT TEST sha="+commit)
            original={}
            for i,theme in enumerate(("Light","Dark")):
                f=root/"raw"/(theme+"-share");f.mkdir(parents=True)
                (f/"test.log").write_text("SYNTHETIC UNIT TEST\nOK (1 test)\n")
                (f/"status.txt").write_text("0")
                original[theme]=synthetic_png(i+1);(f/"paper-25.png").write_bytes(original[theme])
                (f/"paper-25-hierarchy.txt").write_text("SYNTHETIC UNIT TEST HIERARCHY")
                if mode!="missing":(f/"diagnostic-share-functional-proof.txt").write_text("SYNTHETIC UNIT TEST PROOF")
                if mode=="invalid":(f/"diagnostic-share-export-manifest.json").write_text("[]")
            run=subprocess.run([sys.executable,str(TOOL),str(root),"--registry",str(reg),"--scope","C","--platform","android","--commit",commit,
                "--run","synthetic-unit-only","--device","not a device","--os","synthetic","--viewport","1x2","--build-proof",str(build),
                "--cases","share","--no-compact","--group","synthetic-unit-only"],capture_output=True,text=True)
            self.assertTrue((root/"receipt.json").is_file(),run.stderr)
            r=json.loads((root/"receipt.json").read_text());self.assertEqual(r["actualCaptureCount"],2)
            self.assertFalse(r["nativeFunctionalGate"]);self.assertFalse(r["evidenceComplete"])
            for row in r["rows"]:
                self.assertEqual(row["status"],"CAPTURED")
                self.assertEqual((root/row["capture"]).read_bytes(),original[row["theme"]])
                self.assertEqual(row["journeyPassed"],next(j["passed"] for j in r["journeys"] if j["theme"]==row["theme"]))
                self.assertEqual(row["journeyPassed"],mode=="valid")
            self.assertEqual(r["groupFunctionalGate"],mode=="valid")
            self.assertEqual(run.returncode,0 if mode=="valid" else 1)
            if mode!="valid":self.assertTrue(all(j.get("reason") for j in r["journeys"]))
    def test_missing_proof_preserves_raw_but_never_accepts_row(self):self.run_fixture("missing")
    def test_invalid_independent_export_proof_never_accepts_row(self):self.run_fixture("invalid")
    def test_valid_proof_links_native_log_and_row(self):self.run_fixture("valid")

class SupplementalPlatformTests(unittest.TestCase):
    def setUp(self):
        spec=importlib.util.spec_from_file_location("receipt",TOOL)
        self.module=importlib.util.module_from_spec(spec);spec.loader.exec_module(self.module)
        self.canonical={"case":"ordinary","screens":["11.18"]}
        self.additional={"case":"preview-identity","screens":[],"platforms":["android"]}
    def test_android_only_additional_required_without_iphone_false_failure(self):
        select=self.module.applicable_journeys
        self.assertEqual(select([self.canonical,self.additional],"android",["11.18"]),[self.canonical,self.additional])
        self.assertEqual(select([self.canonical,self.additional],"iphone",["11.18"]),[self.canonical])
    def test_canonical_cannot_be_platform_excluded(self):
        with self.assertRaises(ValueError):
            self.module.applicable_journeys([dict(self.canonical,platforms=["android"])],"iphone",["11.18"])
    def test_invalid_or_duplicate_cases_fail_closed(self):
        select=self.module.applicable_journeys
        for bad in ([],["unknown"],["android","android"]):
            with self.assertRaises(ValueError):
                select([self.canonical,dict(self.additional,platforms=bad)],"android",["11.18"])
        with self.assertRaises(ValueError):
            select([self.canonical,self.additional,self.additional],"android",["11.18"])

class DrawingExportOnlyValidatorTests(unittest.TestCase):
    """Synthetic unit fixtures only; the actual native proof is independent."""
    def setUp(self):
        spec=importlib.util.spec_from_file_location("receipt",TOOL)
        self.module=importlib.util.module_from_spec(spec);spec.loader.exec_module(self.module)
    def test_png_identity_and_wrong_source_or_bytes_fail_closed(self):
        from unittest.mock import patch
        with tempfile.TemporaryDirectory(prefix="synthetic-png-validator-unit-only-") as tmp:
            root=pathlib.Path(tmp);token="8a26ea7a-b1f9-4fe5-b8c0-353e03a14834"
            file=root/"diagnostic-real-export.png"
            file.write_bytes(bytes.fromhex("89504e470d0a1a0a")+chunk(b"IHDR",struct.pack(">IIBBBBB",1920,1080,8,6,0,0,0))+
                chunk(b"IDAT",zlib.compress((bytes((0,))+bytes((32,64,128,255))*1920)*1080))+chunk(b"IEND",b""))
            source=TOOL.resolve().parent.parent/"android/app/src/androidTest/assets/paper-drawing-qa-transfer-scene.jpg"
            vid=root/"diagnostic-drawing-export-validation.json";vid.write_text(json.dumps({"nativeSelectedName":"GrapseePaperMP4-"+token+".mp4"}))
            validation=root/"diagnostic-drawing-png-export-validation.json"
            v={"name":file.name,"nativeSelectedName":"GrapseePaperPNG-"+token+".png","sha256":self.module.sha(file),"bytes":file.stat().st_size,
                "width":1920,"height":1080,"activeFrameId":token,"sourceObjectSHA256":self.module.sha(source),"documentSHA256":"a"*64,
                "nativeDecodedNonblank":True,"sourceSampleCount":64,"sourcePixelMAE":4.0,"unchangedPersistedSource":True}
            # Only isolate the already-tested MP4 gate; no synthetic byte
            # claim is ever passed through a hosted native receipt.
            with patch.object(self.module,"verify_drawing_mp4",return_value={"drawingMP4SHA256":"unit-mock-only"}):
                validation.write_text(json.dumps(v));self.assertEqual(self.module.verify_drawing_export_only(root,"android")["drawingPNGSHA256"],self.module.sha(file))
                for bad in ({"sha256":"b"*64},{"sourceObjectSHA256":"c"*64},{"width":1919},{"sourcePixelMAE":18.0},{"sourceSampleCount":63},
                    {"unchangedPersistedSource":False},{"nativeSelectedName":"user.png"},{"nativeDecodedNonblank":False}):
                    validation.write_text(json.dumps(dict(v,**bad)))
                    with self.assertRaises(ValueError):self.module.verify_drawing_export_only(root,"android")
                validation.write_text(json.dumps(v));file.unlink()
                with self.assertRaises(OSError):self.module.verify_drawing_export_only(root,"android")
                with self.assertRaises(ValueError):self.module.verify_drawing_export_only(root,"iphone")

class ScannerCleanupUnitTests(unittest.TestCase):
    """Synthetic unit-only parser fixtures; never native evidence."""
    def setUp(self):
        spec=importlib.util.spec_from_file_location("receipt",TOOL)
        self.module=importlib.util.module_from_spec(spec);spec.loader.exec_module(self.module)
    def test_exact_cleanup_and_actual_guest_binding_fail_closed(self):
        with tempfile.TemporaryDirectory(prefix="synthetic-scan-cleanup-unit-only-") as tmp:
            root=pathlib.Path(tmp);token="8a26ea7a-b1f9-4fe5-b8c0-353e03a14834"
            ready=root/"diagnostic-avd-readiness.txt";end=root/"diagnostic-avd-teardown.txt"
            ready.write_text("avd=paper-batch-c-Light-scan-review\nserial=emulator-5562\nSDK=35\nboot=1\nsize=Override size: 891x1980\ndensity=Override density: 360\nfont=1.0\nfingerprint=synthetic-sdk_gphone-unit-only\n")
            teardown="avd=paper-batch-c-Light-scan-review\nserial=emulator-5562\npid=123\nprocessStopped=true\navdmanagerDeleteSucceeded=true\navdFilesAbsent=true\n";end.write_text(teardown)
            sources=[]
            for i,digest in enumerate(("a"*64,"b"*64),1):
                uri=f"content://media/external/images/media/{i}"
                name=f"GrapseePaperC-{token}-page-{i}.png"
                item={"uri":uri,"name":name,"inputSHA256":digest,"result":"provider-denied-disposable-teardown-required","actualError":"com.grapsee.notes has no access to "+uri}
                sources.append(item)
                (root/f"diagnostic-gallery-selection-{i}-proof.txt").write_text(f"SYNTHETIC UNIT exact file={name}; real ACTION_CLICK; actual foreground scanner returned")
                (root/f"diagnostic-gallery-exact-page-{i}-proof.txt").write_text(f"SYNTHETIC UNIT input sha={digest} normalized")
            (root/"diagnostic-scan-review-functional-proof.txt").write_text("SYNTHETIC UNIT Input sha256="+",".join(s["inputSHA256"] for s in sources))
            pdf=root/"diagnostic-scan-Imported-scan-proof.pdf";pdf.write_bytes(b"%PDF-SYNTHETIC-UNIT-ONLY")
            (root/"diagnostic-scan-Imported-scan-proof-bytes-proof.txt").write_text(f"SYNTHETIC UNIT Exact native scan PDF bytes={pdf.stat().st_size}, pages=2, sha256={self.module.sha(pdf)}; persisted real SCAN attachment ID=synthetic")
            cleanup=root/"diagnostic-scan-gallery-cleanup.json"
            data={"functionalVerified":True,"sources":sources}
            cleanup.write_text(json.dumps(data));valid=self.module.verify_c_scan_cleanup(root,"Light")
            self.assertEqual(valid["actualSourceInputSHA256"],["a"*64,"b"*64])
            for bad in (
                dict(data,functionalVerified=False),
                dict(data,sources=[sources[0],sources[0]]),
                dict(data,sources=[dict(sources[0],uri="content://other/1"),sources[1]]),
                dict(data,sources=[dict(sources[0],actualError="unexpected error"),sources[1]]),
                dict(data,sources=[dict(sources[0],name="user.png"),sources[1]]),
                dict(data,sources=[dict(sources[0],result="deleted",deletedRows=0),sources[1]])):
                cleanup.write_text(json.dumps(bad))
                with self.assertRaises(ValueError):self.module.verify_c_scan_cleanup(root,"Light")
            cleanup.write_text(json.dumps(data))
            for broken in (teardown.replace("avdFilesAbsent=true","avdFilesAbsent=false"),teardown.replace("emulator-5562","emulator-5574")):
                end.write_text(broken)
                with self.assertRaises(ValueError):self.module.verify_c_scan_cleanup(root,"Light")
            end.unlink()
            with self.assertRaises(OSError):self.module.verify_c_scan_cleanup(root,"Light")
            end.write_text(teardown)
            pdf.write_bytes(b"%PDF-CHANGED-SYNTHETIC")
            with self.assertRaises(ValueError):self.module.verify_c_scan_cleanup(root,"Light")

class LauncherRetryUnitTests(unittest.TestCase):
    """Synthetic parser-only unit fixtures, never native or hosted evidence."""
    def test_only_exact_external_preinstall_anr_and_distinct_boot_are_accepted(self):
        spec=importlib.util.spec_from_file_location("receipt",TOOL)
        module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
        with tempfile.TemporaryDirectory(prefix="synthetic-launcher-retry-unit-only-") as tmp:
            root=pathlib.Path(tmp);check=lambda:module.verify_c_launcher_retry(root,"Dark","scanner")
            self.assertIsNone(check())
            old="10200000-0000-4000-8000-000000000001";new="10200000-0000-4000-8000-000000000002"
            avd="paper-batch-c-Dark-scanner";identity=f"avd={avd}\nserial=emulator-5572\n"
            boot=lambda b:identity+f"bootId={b}\nSDK=35\nboot=1\n"
            end=lambda b,p:identity+f"bootId={b}\npid={p}\nprocessStopped=true\navdmanagerDeleteSucceeded=true\navdFilesAbsent=true\n"
            anr_focus="  mCurrentFocus=Window{unit u0 Application Not Responding: com.google.android.apps.nexuslauncher}\n"
            launcher="  mCurrentFocus=Window{unit u0 com.google.android.apps.nexuslauncher/com.google.android.apps.nexuslauncher.NexusLauncherActivity}\n"
            data={
                "retry-first-focus":"before-viewport "+launcher+"before-viewport "+anr_focus,
                "retry-first-window":"Application at fault: ActivityRecord{unit u0 com.google.android.apps.nexuslauncher/.NexusLauncherActivity t7}\n"+anr_focus,
                "retry-first-last-anr":"Reason: Input dispatching timed out (Application does not have a focused window).\n    topResumedActivity=ActivityRecord{unit u0 com.google.android.apps.nexuslauncher/.NexusLauncherActivity t7}\n",
                "retry-first-identity":boot(old),
                "retry-first-teardown":end(old,123)+"phase=launcher-before-viewport\n",
                "retry-first-emulator":f"SYNTHETIC UNIT ONLY androidboot.qemu.avd_name={avd}\n",
                "retry-first-packages":"package:com.google.android.apps.nexuslauncher\n",
                "boot-identity":boot(new),
                "launcher-focus":("before-viewport "+launcher)*3+("after-install "+launcher)*3,
                "readiness":boot(new)+"preflightAttempt=2\nsize=Override size: 891x1980\ndensity=Override density: 360\nfont=1.0\nfingerprint=synthetic-sdk_gphone-unit-only\n",
                "teardown":end(new,456)}
            def path(k):return root/("diagnostic-avd-"+k+".txt")
            for k,v in data.items():path(k).write_text(v)
            accepted=check();self.assertEqual((accepted["oldBootId"],accepted["newBootId"]),(old,new))
            self.assertEqual(len(accepted["firstRawSHA256"]),7)
            for k,bad in (
                ("retry-first-focus",data["retry-first-focus"]+"after-install "+launcher),
                ("retry-first-window",data["retry-first-window"].replace("Application at fault:","Other application:")),
                ("retry-first-window",data["retry-first-window"]+anr_focus),
                ("retry-first-last-anr",data["retry-first-last-anr"].replace("Input dispatching timed out","Other error")),
                ("retry-first-packages",data["retry-first-packages"]+"package:com.grapsee.notes.test\n"),
                ("retry-first-teardown",data["retry-first-teardown"].replace("launcher-before-viewport","viewport-install")),
                ("retry-first-teardown",data["retry-first-teardown"].replace("avdFilesAbsent=true","avdFilesAbsent=false")),
                ("boot-identity",boot(old)),("launcher-focus",("before-viewport "+launcher)*3+("after-install "+launcher)*2),
                ("readiness",data["readiness"].replace(new,old)),("readiness",data["readiness"].replace("emulator-5572","emulator-5574")),
                ("readiness",data["readiness"].replace("891x1980","720x1280")),("readiness",data["readiness"].replace("preflightAttempt=2","preflightAttempt=1")),
                ("teardown",data["teardown"].replace("processStopped=true","processStopped=false")),
                ("retry-first-emulator",data["retry-first-emulator"].replace(avd,"different-guest"))):
                path(k).write_text(bad)
                with self.subTest(k=k),self.assertRaises(ValueError):check()
                path(k).write_text(data[k])
            path("retry-first-identity").unlink()
            with self.assertRaises(OSError):check()
            for k in data:
                if k.startswith("retry-first-") and path(k).exists():path(k).unlink()
            with self.assertRaises(ValueError):check()

class MalformedDrawingScopeProofTests(unittest.TestCase):
    def test_actual_missing_raw_or_wrong_scope_never_passes(self):
        import pathlib,tempfile
        spec=importlib.util.spec_from_file_location("receipt",TOOL)
        module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
        with tempfile.TemporaryDirectory(prefix="synthetic-malformed-scope-only-") as d:
            folder=pathlib.Path(d)
            for platform in ("android","iphone"):
                with self.assertRaises(ValueError):module.verify_drawing_malformed_gdraw(folder,platform)

if __name__=="__main__":
    unittest.main()
