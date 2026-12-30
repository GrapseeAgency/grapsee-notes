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

if __name__=="__main__":
    unittest.main()
