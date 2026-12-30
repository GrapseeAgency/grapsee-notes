#!/usr/bin/env python3
"""Synthetic verifier unit tests only; never native storage evidence."""
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

SOURCE = Path(__file__).with_name("paper-storage-iphone-receipt.py")
spec = importlib.util.spec_from_file_location("native_storage_receipt", SOURCE)
receipt = importlib.util.module_from_spec(spec)
spec.loader.exec_module(receipt)
SHA = "1" * 40
UDID = "12345678-1234-1234-1234-123456789012"


class StorageReceiptVerifierTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        def write(name, text):
            (self.root/name).write_text(text)
        write("source-provenance.json", json.dumps({"commit":SHA, "files":{
            name: {"bytes":100,"sha256":"a"*64} for name in (
            "ios/Package.swift","ios/Sources/NotesCore/StrictPrivateJSON.swift",
            "ios/Tests/NotesCoreTests/PrivateStorageIntegrityTests.swift")}}))
        bundle = self.root/"StorageNative.xcresult"
        bundle.mkdir(); (bundle/"SYNTHETIC_NOT_NATIVE").write_text("Verifier unit test only")
        write("status.txt", "0\n")
        write("xcode-version.txt", "Synthetic Xcode format\n")
        write("iphone-sdk-version.txt", "18.5\n")
        write("package-scheme.txt", "NotesCore-Package\n")
        write("schemes.json", json.dumps({"workspace":{"schemes":["NotesCore-Package"]}}))
        write("simulator.txt", "device=com.apple.CoreSimulator.SimDeviceType.iPhone-16\n"
              "runtime=com.apple.CoreSimulator.SimRuntime.iOS-18-5\nudid="+UDID+"\nscheme=NotesCore-Package\n")
        write("xcode-destinations.txt", "{ platform:iOS Simulator, id:"+UDID+" }\n")
        write("cleanup-status.txt","deleted="+UDID+"\n")
        write("cleanup.log","")
        write("post-cleanup-devices.json",json.dumps({"devices":{"runtime":[]}}))
        write("test.log", "Synthetic verifier-only log\nPRIVATE_STORAGE_LARGE_TEST bytes=1120462 writeSeconds=0.5 readSeconds=0.2\n** TEST SUCCEEDED **\n")
        write("result-summary.json", json.dumps({"totalTestCount":6,"passedTests":6,"failedTests":0,
            "skippedTests":0,"result":"Passed","expectedFailures":0,"testFailures":[]}))
        self.methods = [{"nodeType":"Test Case","nodeIdentifier":receipt.SUITE+"/"+name+"()",
            "name":name+"()","result":"Passed"} for name in sorted(receipt.CASES)]
        self.write_methods(self.methods)

    def write_methods(self, methods):
        (self.root/"result-tests.json").write_text(json.dumps({"testNodes":[{"nodeType":"Unit test bundle",
            "name":"NotesCoreTests","children":[{"nodeType":"Test Suite","name":receipt.SUITE,
            "nodeIdentifier":receipt.SUITE,"children":methods}]}]}))

    def inspect(self):
        return receipt.inspect(self.root, SHA)

    def test_accepts_intended_exact_result_structure(self):
        r=self.inspect()
        self.assertTrue(r["passed"])
        self.assertEqual(len(r["tests"]),6)
        self.assertEqual(r["canonicalFrames"],0)
        self.assertEqual(r["actualLargeNotebook"]["bytes"],1120462)
        self.assertEqual(set(r["xcresultMembers"]),{"SYNTHETIC_NOT_NATIVE"})

    def test_rejects_missing_duplicate_or_unexpected_method(self):
        for methods in (self.methods[:-1],self.methods+[self.methods[0]],
                        self.methods+[{"nodeType":"Test Case","name":"testUnexpected","result":"Passed"}]):
            self.write_methods(methods)
            self.assertFalse(self.inspect()["passed"])

    def test_rejects_skipped_or_failed_method_and_summary(self):
        modified=[dict(x) for x in self.methods]
        modified[0]["result"]="Skipped"; self.write_methods(modified)
        self.assertFalse(self.inspect()["passed"])
        self.write_methods(self.methods)
        (self.root/"result-summary.json").write_text(json.dumps({"totalTestCount":6,"passedTests":5,
             "failedTests":1,"skippedTests":0,"result":"Failed"}))
        self.assertFalse(self.inspect()["passed"])

    def test_rejects_wrong_source_or_destination(self):
        data=json.loads((self.root/"source-provenance.json").read_text())
        data["commit"]="2"*40
        (self.root/"source-provenance.json").write_text(json.dumps(data))
        self.assertFalse(self.inspect()["passed"])
        data["commit"]=SHA
        (self.root/"source-provenance.json").write_text(json.dumps(data))
        (self.root/"xcode-destinations.txt").write_text("{ platform:macOS }")
        self.assertFalse(self.inspect()["passed"])

    def test_rejects_leaked_disposable_simulator_or_symlink_result(self):
        (self.root/"post-cleanup-devices.json").write_text(json.dumps({"devices":{"runtime":[{"udid":UDID}]}}))
        self.assertFalse(self.inspect()["passed"])
        (self.root/"post-cleanup-devices.json").write_text(json.dumps({"devices":{"runtime":[]}}))
        bundle=self.root/"StorageNative.xcresult"
        (bundle/"unexpected-link").symlink_to(bundle/"SYNTHETIC_NOT_NATIVE")
        self.assertFalse(self.inspect()["passed"])

    def test_rejects_missing_result_or_real_large_metric(self):
        (self.root/"test.log").write_text("** TEST SUCCEEDED **\n")
        self.assertFalse(self.inspect()["passed"])
        (self.root/"result-tests.json").unlink()
        self.assertFalse(self.inspect()["passed"])


if __name__ == "__main__":
    unittest.main()
