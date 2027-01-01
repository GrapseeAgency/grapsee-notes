"""Synthetic verifier-only rules. No native artifact, screenshot or pixel
acceptance is asserted by these tests."""
import json,tempfile,unittest
from pathlib import Path
from unittest.mock import patch
import paper_iphone_assets_raw_transfer as T

REV="a"*40
class TransferTests(unittest.TestCase):
    def setUp(self):
        self.t=tempfile.TemporaryDirectory();self.d=Path(self.t.name)
        self.raw=self.d/"raw-input";self.raw.mkdir()
        self.runner=self.d/"runner";self.runner.mkdir()
        self.local=self.d/"linux-source.json"
        self.local.write_text(json.dumps(dict(revision=REV,platform="iphone-assets",files={"synthetic":True})))
        for n in ("source-manifest-before.json","source-manifest-after.json","source-manifest-after-cases.json"):
            (self.raw/n).write_bytes(self.local.read_bytes())
        for label in T.LABELS:
            case=self.raw/"raw"/label;case.mkdir(parents=True)
            (case/"actual-fixture.txt").write_text("synthetic verifier fixture "+label)
            original=self.runner/("paper-authentic-asset-"+label+".xcresult");original.mkdir()
            (original/"Info.plist").write_text("synthetic only")
            (original/"Data").mkdir();(original/"Data"/"token").write_text(label)
        self.out=self.d/"receipt"
    def tearDown(self):self.t.cleanup()
    def create(self):T.create(self.raw,self.runner,REV,"123","1")
    def validate(self):return T.validate(self.raw,REV,"123","1",self.local)
    def test_exact_replay_and_must_not_mutate_original(self):
        self.create();before=T.inventory(self.raw)
        manifest=self.validate();self.assertEqual(len(manifest["files"]),16)
        self.assertEqual(T.inventory(self.raw),before)
        for label in T.LABELS:
            source=self.runner/("paper-authentic-asset-"+label+".xcresult")
            self.assertEqual(T.inventory(source),T.inventory(self.raw/"raw"/label/"Native.xcresult"))
        for revision,run,attempt in (("b"*40,"123","1"),(REV,"124","1"),(REV,"123","2")):
            with self.assertRaises(ValueError):T.validate(self.raw,revision,run,attempt,self.local)
        with self.assertRaises(ValueError):self.create()
    def test_mutated_raw_extra_file_and_local_source_refused(self):
        self.create();f=self.raw/"raw"/T.LABELS[0]/"actual-fixture.txt";old=f.read_bytes()
        f.write_text("changed")
        with self.assertRaisesRegex(ValueError,"inventory"):self.validate()
        f.write_bytes(old);extra=self.raw/"other.txt";extra.write_text("unscoped")
        with self.assertRaisesRegex(ValueError,"inventory"):self.validate()
        extra.unlink();self.local.write_text("{}")
        with self.assertRaisesRegex(ValueError,"source manifest"):self.validate()
    def test_missing_actual_original_result_is_fail_closed(self):
        import shutil
        shutil.rmtree(self.runner/("paper-authentic-asset-"+T.LABELS[-1]+".xcresult"))
        self.create()
        with self.assertRaisesRegex(ValueError,"original native XCTest result"):self.validate()
    def test_symlink_not_copied_or_observed(self):
        target=self.runner/("paper-authentic-asset-"+T.LABELS[0]+".xcresult")
        (target/"unsafe").symlink_to(self.local)
        with self.assertRaisesRegex(ValueError,"Unsafe"):self.create()
        self.assertFalse((self.raw/"raw"/T.LABELS[0]/"Native.xcresult").exists())
    def test_aggregate_requires_both_independent_gates_and_preserves_exact_raw(self):
        self.create();before=T.inventory(self.raw)
        # Only a pure predicate fixture, never a native/actual screenshot pass.
        def simulated_strict(root,rev,partition):
            self.assertEqual(rev,REV);self.assertEqual(partition,"ui")
            return dict(gatePassed=True,rawFileSHA256={k:v["sha256"] for k,v in T.inventory(root).items()})
        with patch("paper_iphone_assets_receipt.seal",side_effect=simulated_strict):
            self.assertEqual(T.seal(self.raw,self.out,REV,"123","1","success","success",self.local),0)
        proof=json.loads((self.out/"transfer-receipt.json").read_text())
        self.assertTrue(proof["gatePassed"]);self.assertTrue(proof["immutableRawVerified"]);self.assertTrue(proof["strictGatePassed"])
        self.assertEqual(T.inventory(self.raw),before)
    def test_missing_preflight_and_native_failure_never_accept(self):
        self.create()
        with patch("paper_iphone_assets_receipt.seal") as strict:
            self.assertEqual(T.seal(self.raw,self.out,REV,"123","1","success","failure",self.local),1)
            strict.assert_not_called()
        result=json.loads((self.out/"transfer-receipt.json").read_text())
        self.assertTrue(result["immutableRawVerified"]);self.assertFalse(result["gatePassed"]);self.assertFalse(result["strictGatePassed"])
        # Synthetic test of aggregate predicate only; no actual test result.
        def simulated_strict(root,rev,partition):
            return dict(gatePassed=True,rawFileSHA256={k:v["sha256"] for k,v in T.inventory(root).items()})
        other=self.d/"failed-native"
        with patch("paper_iphone_assets_receipt.seal",side_effect=simulated_strict):
            self.assertEqual(T.seal(self.raw,other,REV,"123","1","failure","success",self.local),1)
        result=json.loads((other/"transfer-receipt.json").read_text())
        self.assertFalse(result["gatePassed"]);self.assertEqual(result["nativeJobResult"],"failure")
    def test_raw_change_during_strict_is_never_reported_immutable(self):
        self.create()
        def mutated(root,rev,partition):
            (root/"raw"/T.LABELS[0]/"actual-fixture.txt").write_text("simulated corruption")
            return dict(gatePassed=True,rawFileSHA256={k:v["sha256"] for k,v in T.inventory(root).items()})
        with patch("paper_iphone_assets_receipt.seal",side_effect=mutated):
            self.assertEqual(T.seal(self.raw,self.out,REV,"123","1","success","success",self.local),1)
        result=json.loads((self.out/"transfer-receipt.json").read_text())
        self.assertFalse(result["gatePassed"]);self.assertFalse(result["strictGatePassed"]);self.assertFalse(result["immutableRawVerified"])
    def test_strict_raw_inventory_mismatch_never_accepted(self):
        self.create()
        with patch("paper_iphone_assets_receipt.seal",return_value={"gatePassed":True,"rawFileSHA256":{}}):
            self.assertEqual(T.seal(self.raw,self.out,REV,"123","1","success","success",self.local),1)
        result=json.loads((self.out/"transfer-receipt.json").read_text())
        self.assertFalse(result["gatePassed"]);self.assertFalse(result["strictGatePassed"])
if __name__=="__main__":unittest.main()
