"""Synthetic matcher fixtures for observed XCResult naming only, no native credit."""
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from paper_iphone_attachment_name import exact_iphone_attachment_name as matches

UUID="AAD7F3C4-4E98-4213-B7A1-3870A071F1CE"
TOKEN="_0_"+UUID
ROOT=Path(__file__).parent
def load(name):
    spec=importlib.util.spec_from_file_location(name,ROOT/(name+".py"))
    value=importlib.util.module_from_spec(spec);spec.loader.exec_module(value);return value

class AttachmentMatcherTests(unittest.TestCase):
    def test_observed_dotted_canonical_and_hierarchy(self):
        self.assertTrue(matches("paper-11"+TOKEN+".01","paper-11.01",".png"))
        self.assertTrue(matches("paper-11"+TOKEN+".06-hierarchy","paper-11.06-hierarchy",".txt"))
        self.assertTrue(matches("diagnostic-paper-drawing-11"+TOKEN+".19-proof","diagnostic-paper-drawing-11.19-proof",".txt"))
    def test_strict_suffix_owner_and_uuid(self):
        for actual in ("paper-11"+TOKEN+".02","paper-11"+TOKEN+".01-hierarchy",
                       "diagnostic-paper-11"+TOKEN+".01","paper-11_0_notuuid.01",
                       "paper-11"+TOKEN+".01-extra","paper-11.01_unrelated",
                       "paper-11.01"+TOKEN+".txt","paper-11_00_"+UUID+".01"):
            self.assertFalse(matches(actual,"paper-11.01",".png"),actual)
        self.assertTrue(matches("paper-11.01","paper-11.01",".png"))
        self.assertTrue(matches("paper-11.01"+TOKEN+".png","paper-11.01",".png"))
        self.assertTrue(matches("paper-05"+TOKEN+".png","paper-05",".png"))
    def test_both_receipt_selectors_keep_type_path_and_uniqueness(self):
        scope=load("paper-native-scope-receipt");foundation=load("paper-phase1-receipt")
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp);folder=root/"raw"/"Light";folder.mkdir(parents=True)
            entries=[dict(suggestedHumanReadableName="paper-11"+TOKEN+".06",exportedFileName="original.png"),
                     dict(suggestedHumanReadableName="paper-11"+TOKEN+".06-hierarchy",exportedFileName="original.txt")]
            def put(items):(folder/"manifest.json").write_text(json.dumps([{"attachments":items}]))
            put(entries)
            self.assertEqual(scope.raw_capture(folder,"iphone","11.06"),(folder/"original.png",folder/"original.txt"))
            self.assertEqual(foundation.source(root,"iphone","Light","11.06"),(folder/"original.png",folder/"original.txt"))
            for bad in (dict(entries[0]),dict(entries[0],exportedFileName="other.png")):
                put(entries+[bad])
                with self.assertRaises(ValueError):scope.raw_capture(folder,"iphone","11.06")
                with self.assertRaises(ValueError):foundation.source(root,"iphone","Light","11.06")
            for bad in ("../escaped.png","wrong.txt"):
                put([dict(entries[0],exportedFileName=bad),entries[1]])
                with self.assertRaises(ValueError):scope.raw_capture(folder,"iphone","11.06")
                with self.assertRaises(ValueError):foundation.source(root,"iphone","Light","11.06")
    def test_dotted_foundation_diagnostic_remains_diagnostic_only(self):
        foundation=load("paper-phase1-receipt")
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp);folder=root/"raw"/"Dark";folder.mkdir(parents=True)
            actual="diagnostic-paper-11"+TOKEN+".06-route-hierarchy"
            (folder/"diag.txt").write_text("SYNTHETIC ONLY")
            (folder/"manifest.json").write_text(json.dumps([{"attachments":[{"suggestedHumanReadableName":actual,"exportedFileName":"diag.txt"}]}]))
            records=foundation.preserve_iphone_diagnostics(root,"Dark")
            self.assertEqual(len(records),1);self.assertEqual(records[0]["kind"],"diagnostic-only")
            with self.assertRaises(ValueError):foundation.source(root,"iphone","Dark","11.06")

if __name__=="__main__":unittest.main()
