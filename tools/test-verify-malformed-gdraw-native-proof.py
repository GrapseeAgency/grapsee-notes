#!/usr/bin/env python3
"""Synthetic-only verifier exercises. These are never native evidence."""
import copy, hashlib, importlib.util, json, pathlib, struct, tempfile, unittest, zlib

HERE=pathlib.Path(__file__).parent
spec=importlib.util.spec_from_file_location("malformed_verifier",HERE/"verify-malformed-gdraw-native-proof.py")
v=importlib.util.module_from_spec(spec);spec.loader.exec_module(v)

def encode(value):return json.dumps(value,separators=(",",":"),ensure_ascii=False).encode("utf-8")

def png(blank=False):
    w,h=1980,891
    row=bytes([0])+b"".join(bytes((0,0,0)) if blank else bytes((x%256,(x*3)%256,(x*7)%256)) for x in range(w))
    def chunk(kind,data):return struct.pack(">I",len(data))+kind+data+struct.pack(">I",zlib.crc32(kind+data)&0xffffffff)
    return b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",w,h,8,2,0,0,0))+chunk(b"IDAT",zlib.compress(row*h))+chunk(b"IEND",b"")

class SyntheticVerifierTests(unittest.TestCase):
    """Only temporary synthetic schema and screen-shaped bytes, not app captures."""
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory(prefix="synthetic-verifier-only-");self.root=pathlib.Path(self.temp.name)
        self.saved={"schemaVersion":2,"id":"fixture","title":"Synthetic fixture","activeFrameId":"f","activeLayerId":"l","frames":[{"id":"f","layers":[{"id":"l","objects":[{"id":"o","kind":"image","points":[]}]}]}]}
        live=copy.deepcopy(self.saved);live["frames"][0]["layers"][0]["objects"].append({"id":"s","kind":"stroke","points":[{"x":.2,"y":.3},{"x":.4,"y":.5}]})
        valid=copy.deepcopy(self.saved);valid["id"]="project-a";valid["title"]="Project A";valid=encode(valid);saved=encode(self.saved)
        notebook=encode({"notes":[{"title":"Paper drawing reference fixture","body":"Synthetic editable source","attachments":[{"id":"fixture","size":len(saved)}]}]})
        self.data={"validSource":valid,"invalidSource":valid.replace(v.MARKER,b"\xc3\x28"),"notebookBefore":notebook,"notebookAfter":notebook,"savedBefore":saved,"savedAfter":saved,"liveBefore":encode(live),"liveAfter":encode(live)}
        self.proof={"scope":"NONCANONICAL actual original-byte native rejection","actualVisibleError":v.ERROR,"actualNoReplaceModal":True,"actualUndoRedoUndoExact":True}
        self.write_data();(self.root/"status.txt").write_text("0\n");(self.root/"test.log").write_text("OK (1 test)\n")
        (self.root/"diagnostic-drawing-import-confirmation-owner-proof.txt").write_text("SYNTHETIC VERIFIER ONLY: actual malformed original UTF-8 GDRAW rejected; actual Undo/Redo/Undo; actual editable GDRAW A/B and PDF A/B; genuine local B OCR")
        self.hierarchy=self.root/"diagnostic-transfer-malformed-gdraw-actual-rejection.txt";self.hierarchy.write_text("SYNTHETIC ONLY; package=com.grapsee.notes\ntext="+v.ERROR+" visible=true\n")
        self.screen=self.root/"diagnostic-transfer-malformed-gdraw-actual-rejection.png";self.screen.write_bytes(png())
    def tearDown(self):self.temp.cleanup()
    def write_data(self):
        self.proof["actualRawFiles"]={}
        for k,raw in self.data.items():
            name=v.PREFIX+v.NAMES[k];(self.root/name).write_bytes(raw);self.proof["actualRawFiles"][k]={"file":name,"bytes":len(raw),"sha256":v.digest(raw)}
        for k,n in {"actualInvalidSourceSHA256":"invalidSource","actualValidSourceSHA256":"validSource","actualNotebookSHA256":"notebookAfter","actualSavedDrawingSHA256":"savedAfter","actualUnsavedDrawingSHA256":"liveAfter"}.items():self.proof[k]=v.digest(self.data[n])
        self.write_proof()
    def write_proof(self):(self.root/(v.PREFIX+"native-proof.json")).write_bytes(encode(self.proof))
    def refuses(self):
        with self.assertRaises(ValueError):v.verify(self.root)
    def test_synthetic_verifier_structure_only(self):
        result=v.verify(self.root);self.assertTrue(result["actualMalformedGdrawRejection"]);self.assertFalse(result["canonicalCredit"])
    def test_changed_other_invalid_byte_even_with_fresh_hash(self):
        self.data["invalidSource"]+=b" ";self.write_data();self.refuses()
    def test_durable_raw_change_even_with_fresh_hash(self):
        self.data["notebookAfter"]+=b" ";self.write_data();self.refuses()
    def test_no_real_unsaved_stroke(self):
        self.data["liveBefore"]=self.data["liveAfter"]=self.data["savedBefore"];self.write_data();self.refuses()
    def test_missing_visible_error(self):
        self.hierarchy.write_text("SYNTHETIC ONLY; package=com.grapsee.notes\ntext=wrong visible=true\n");self.refuses()
    def test_replace_dialog_present(self):
        self.hierarchy.write_text(self.hierarchy.read_text()+"text=Replace current editable drawing? visible=true\n");self.refuses()
    def test_blank_diagnostic(self):self.screen.write_bytes(png(blank=True));self.refuses()
    def test_actual_hash_mismatch(self):
        (self.root/(v.PREFIX+v.NAMES["savedBefore"])).write_bytes(b"{}");self.refuses()
    def test_instrumentation_failure(self):
        (self.root/"status.txt").write_text("1\n");self.refuses()
    def test_undo_not_proven(self):
        self.proof["actualUndoRedoUndoExact"]=False;self.write_proof();self.refuses()

if __name__=="__main__":unittest.main()
