#!/usr/bin/env python3
"""Pure receipt structure regression, never a native capture or OS proof."""
import importlib.util,json,pathlib,unittest
spec=importlib.util.spec_from_file_location("paper_d_native_proof",pathlib.Path(__file__).with_name("paper-d-native-proof.py"))
proof=importlib.util.module_from_spec(spec);spec.loader.exec_module(proof)
class DurableStructureTests(unittest.TestCase):
    def test_tuple_and_json_array_same_original_bytes(self):
        actual={"actualAttachmentBytes":{"id":("file.pdf","abc")},"count":1}
        self.assertTrue(proof.same_receipt_result(actual,json.loads(json.dumps(actual))))
    def test_changed_hash_or_omission_still_rejects(self):
        actual={"actualAttachmentBytes":{"id":("file.pdf","abc")},"count":1}
        sealed=json.loads(json.dumps(actual));sealed["actualAttachmentBytes"]["id"][1]="modified"
        self.assertFalse(proof.same_receipt_result(actual,sealed))
        self.assertFalse(proof.same_receipt_result(actual,{"count":1}))
if __name__=="__main__":unittest.main()
