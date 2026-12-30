#!/usr/bin/env python3
"""Synthetic parser unit regressions only. No input is native evidence."""
import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest
import zlib

from paper_d_offline_smoke_receipt import (
    FIXTURE_PATH, FIXTURE_SHA256, REQUIRED_STAGES, SCREEN_NAMES, sha,
    verify_offline_journey, verify_offline_state, png_pixels
)

TOKEN = "8a26ea7a-b1f9-4fe5-b8c0-353e03a14834"
ATTACH = "1eb5abc9-bde1-4654-bd4f-b9ba789fa5f5"
BOOT = "f5144c70-615b-4ec8-9cf1-bc5135523893"
# These are temporary synthetic tests of the verifier, never proof artifacts.
URI = "content://com.android.providers.media.documents/document/image%3A42"


def chunk(kind, value):
    return struct.pack(">I", len(value)) + kind + value + struct.pack(">I", zlib.crc32(kind + value) & 0xffffffff)


def synthetic_png(uniform=False, kind="color"):
    # Test the actual PNG parser, not native execution. Synthetic pixels are
    # never placed in a workflow evidence path or represented as screenshots.
    width, height = 891, 1980
    colored = b"\0" + bytes(v for x in range(width) for v in ((x // 20) % 255, ((x // 40) * 13) % 255, 190, 255))
    white = b"\0" + bytes((255,255,255,255))*width
    black = b"\0" + bytes((0,0,0,255))*width
    near = b"\0" + bytes(v for x in range(width) for v in (250+x%5,250,250,255))
    transparent = b"\0" + bytes(v for x in range(width) for v in (x%255, x%255, 190, 0))
    if uniform:
        rows = black*height
    elif kind=="white":
        rows = white*height
    elif kind=="near":
        rows = near*height
    elif kind=="bars-only":
        rows = colored*80 + black*(height-160) + colored*80
    elif kind=="tiny-content":
        rows = white*300 + colored*5 + white*(height-305)
    elif kind=="transparent":
        rows = transparent*height
    else:
        rows = colored*height
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")


class OfflineSmokeProofTests(unittest.TestCase):
    def network(self, root, phase, uptime, boot=BOOT, default="none", airplane="1", wifi="0", data="0"):
        base = root / ("diagnostic-offline-" + phase)
        for suffix, value in {
            "airplane": airplane + "\n", "wifi": wifi + "\n", "data": data + "\n",
            "wifi-status": "Wifi is disabled\n", "connectivity": "Synthetic parser input\n  Active default network: " + default + "\n",
            "identity": f"avd=paper-d-offline-smoke\nserial=emulator-5558\nbootId={boot}\nuptime={uptime} 100.0\n"
        }.items():
            root.joinpath(base.name + "-" + suffix + ".txt").write_text(value)

    def fixture(self, root):
        self.network(root, "pre", "100.25")
        self.network(root, "post", "140.25")
        root.joinpath("diagnostic-offline-device.txt").write_text(
            "avd=paper-d-offline-smoke\nserial=emulator-5558\nsdk=35\nboot=1\nfingerprint=sdk_gphone_SYNTHETIC_PARSER_ONLY\nsize=Override size: 891x1980\ndensity=Override density: 360\nfont=1.0\n"
        )
        root.joinpath("diagnostic-offline-avd-teardown.txt").write_text(f"avd=paper-d-offline-smoke\nserial=emulator-5558\nbootId={BOOT}\npid=1234\nprocessStopped=true\navdmanagerDeleteSucceeded=true\navdFilesAbsent=true\n")
        root.joinpath("status.txt").write_text("0\n")
        root.joinpath("diagnostic-instrument-exit.txt").write_text("0\n")
        root.joinpath("test.log").write_text("SYNTHETIC PARSER ONLY\nOK (1 test)\n")
        checkpoints = [f"{i+1} actual stage={s}" for i,s in enumerate(REQUIRED_STAGES)]
        root.joinpath("diagnostic-native-stages.txt").write_text("\n".join(checkpoints) + "\n")
        root.joinpath("diagnostic-offline-stage-logcat.txt").write_text("--------- beginning of main\n"+"\n".join("I/PaperOfflineSmoke( 1234): "+line for line in checkpoints)+"\n")
        source = FIXTURE_PATH.read_bytes()
        assert sha(source) == FIXTURE_SHA256
        for f in ("source", "copy"):
            root.joinpath(f"diagnostic-offline-{f}.png").write_bytes(source)
        for name in SCREEN_NAMES:
            root.joinpath(f"diagnostic-offline-{name}.png").write_bytes(synthetic_png())
        title = "Paper Offline Smoke " + TOKEN
        body = "Offline attachment roundtrip " + TOKEN
        name = "GrapseePaperOffline-" + TOKEN + ".png"
        # Explicit temporary synthetic parser-only hierarchy fixtures.
        values={"picker": (name,), "saved-reader": (title,body,name), "preview": (name,),
                "attachment-copy": (name,"Copy saved."), "notebook-save":("Notebook copy saved and verified.",)}
        for screen, labels in values.items():
            owner="com.google.android.documentsui" if screen=="picker" else "com.grapsee.notes"
            rows=[f"NONCANONICAL actual native window package={owner}"]
            rows.extend(f"synthetic unit-only text={v} desc=null frame=[1,1][50,50] visible=true clickable=false" for v in labels)
            root.joinpath(f"diagnostic-offline-{screen}.txt").write_text("\n".join(rows)+"\n")
        notebook = {
            "notes": [{"id": TOKEN, "title": title, "body": body, "viewedAt": 100,
                       "attachments": [{"id": ATTACH, "name": name, "mime": "image/png", "size": len(source),
                                        "uri": URI, "sourceKind": "IMAGE"}]}],
            "deletedNotes": [], "revisions": []
        }
        attachment_before = json.dumps(notebook, separators=(",",":")).encode()
        root.joinpath("diagnostic-offline-attachment-notebook-before.json").write_bytes(attachment_before)
        notebook["notes"][0]["viewedAt"] = 101
        before = json.dumps(notebook, separators=(",",":")).encode()
        root.joinpath("diagnostic-offline-notebook-before.json").write_bytes(before)
        root.joinpath("diagnostic-offline-notebook-actual.json").write_bytes(before)
        inventory = {"files/notes-v1.json": sha(before), "preferences/grapsee.appearance": "a"*64,
                     "preferences/paper-profile": "b"*64}
        proof = {
            "noteId": TOKEN, "attachmentId": ATTACH, "title": title, "body": body, "sourceName": name,
            "attachmentUri": URI, "sourceInputUri":"content://media/external/downloads/2", "mime": "image/png", "bytes": len(source), "copyBytes": len(source), "notebookBytes": len(before),
            "sourceSHA256": sha(source), "copySHA256": sha(source), "notebookBeforeSHA256": sha(before), "notebookActualSHA256": sha(before),
            "attachmentNotebookSHA256":sha(attachment_before),
            "nativeCopyDestination": "GrapseePaperC-" + TOKEN + "-copy.png",
            "nativeNotebookDestination": "Grapsee-notebook-qa-" + TOKEN + ".json",
            "privateBefore": inventory, "privateAfter": dict(inventory),
            "attachmentPrivateBefore": dict(inventory, **{"files/notes-v1.json":sha(attachment_before)}),
            "attachmentPrivateAfter":dict(inventory, **{"files/notes-v1.json":sha(attachment_before)}),
            **{x: True for x in ("actualUniqueNativeSource", "nativeAttachmentCopy", "actualNotebookExport", "relaunchVerified",
                                 "persistedGrant", "privateInventoryUnchanged", "noExternalRecipient", "activityClosedAndRelaunched")}
        }
        self.write_proof(root, proof)
        return proof

    def write_proof(self, root, proof):
        root.joinpath("diagnostic-offline-integrity.json").write_text(json.dumps(proof))

    def test_offline_actual_state_requires_positive_unique_no_default(self):
        with tempfile.TemporaryDirectory(prefix="synthetic-offline-parser-") as d:
            root = Path(d)
            self.network(root, "pre", "100.25")
            self.assertEqual("none", verify_offline_state(root, "pre")["activeDefaultNetwork"])
            for bad in ({"default":"101"}, {"default":"none\nActive default network: none"},
                        {"airplane":"0"}, {"wifi":"1"}, {"data":"1"}, {"boot":"unknown"}):
                self.network(root, "pre", "100.25", **bad)
                with self.assertRaises(ValueError): verify_offline_state(root, "pre")
            self.network(root, "pre", "100.25")
            root.joinpath("diagnostic-offline-pre-connectivity.txt").write_text("No actual positive default record")
            with self.assertRaises(ValueError): verify_offline_state(root, "pre")

    def test_exact_same_state_and_byte_contract_with_negative_mutations(self):
        with tempfile.TemporaryDirectory(prefix="synthetic-offline-parser-") as d:
            root = Path(d); proof = self.fixture(root)
            passed = verify_offline_journey(root)
            self.assertTrue(passed["passed"]); self.assertFalse(passed["canonicalReferenceCredit"])
            self.assertEqual(FIXTURE_SHA256, passed["sourceSHA256"])
            for bad in ({"persistedGrant":False}, {"relaunchVerified":False}, {"noExternalRecipient":False},
                        {"copySHA256":"b"*64}, {"notebookActualSHA256":"b"*64}, {"attachmentUri":"file:///tmp/notebook"},
                        {"title":"wrong"}, {"privateAfter":{}}, {"nativeNotebookDestination":"elsewhere.json"},
                        {"copyBytes":1}, {"attachmentId":TOKEN}, {"sourceInputUri":"content://arbitrary/downloads/2"},
                        {"attachmentPrivateAfter":{}}, {"attachmentPrivateBefore": {"files/notes-v1.json":"f"*64}},
                        {"attachmentNotebookSHA256":sha(b"wrong")}):
                self.write_proof(root, dict(proof, **bad))
                with self.assertRaises((ValueError,KeyError)): verify_offline_journey(root)
            self.write_proof(root,proof)
            self.network(root, "post", "99.0")
            with self.assertRaises(ValueError): verify_offline_journey(root)
            self.network(root,"post","140.25",boot=TOKEN)
            with self.assertRaises(ValueError): verify_offline_journey(root)
            self.network(root,"post","140.25")
            teardown=root/"diagnostic-offline-avd-teardown.txt";raw=teardown.read_bytes()
            teardown.write_bytes(raw.replace(b"avdFilesAbsent=true",b"avdFilesAbsent=false"))
            with self.assertRaises(ValueError):verify_offline_journey(root)
            teardown.write_bytes(raw.replace(BOOT.encode(),TOKEN.encode()))
            with self.assertRaises(ValueError):verify_offline_journey(root)
            teardown.unlink()
            with self.assertRaises(ValueError):verify_offline_journey(root)
            teardown.write_bytes(raw)

    def test_rejects_missing_stages_wrong_copy_and_black_png(self):
        with tempfile.TemporaryDirectory(prefix="synthetic-offline-parser-") as d:
            root = Path(d); self.fixture(root)
            source = root.joinpath("diagnostic-offline-source.png").read_bytes()
            copy = root.joinpath("diagnostic-offline-copy.png")
            copy.write_bytes(source[:-1]+bytes([source[-1]^1]))
            with self.assertRaises(ValueError): verify_offline_journey(root)
            copy.write_bytes(source)
            stage = root.joinpath("diagnostic-native-stages.txt")
            saved = stage.read_bytes()
            stage.write_text("1 actual stage=offline actual new note saved\n")
            with self.assertRaises(ValueError): verify_offline_journey(root)
            stage.write_bytes(saved)
            png = root.joinpath("diagnostic-offline-picker.png")
            png.write_bytes(synthetic_png(uniform=True))
            with self.assertRaises(ValueError): verify_offline_journey(root)
            png.write_bytes(synthetic_png())
            data=png.read_bytes()
            with self.assertRaises(ValueError): png_pixels(data[:-1]+bytes([data[-1]^1]),891,1980,True)
            notebook = root.joinpath("diagnostic-offline-notebook-actual.json")
            notebook.write_bytes(notebook.read_bytes()+b"\n")
            with self.assertRaises(ValueError): verify_offline_journey(root)

    def test_actual_logcat_exact_timestamp_order_single_pid_and_hierarchy_fail_closed(self):
        with tempfile.TemporaryDirectory(prefix="synthetic-offline-link-parser-") as d:
            root=Path(d);self.fixture(root)
            logcat=root/"diagnostic-offline-stage-logcat.txt";correct=logcat.read_text();lines=correct.splitlines()
            for broken in ("\n".join(lines[:-1])+"\n",correct+lines[-1]+"\n",
                           "\n".join([lines[0],lines[2],lines[1],*lines[3:]])+"\n",
                           correct.replace("1234): 2 actual","9999): 2 actual"),
                           correct.replace("1234): 2 actual","1234): 3 actual"),
                           correct.replace("I/PaperOfflineSmoke","I/OtherTag")):
                logcat.write_text(broken)
                with self.assertRaises(ValueError):verify_offline_journey(root)
            logcat.write_text(correct);p=root/"diagnostic-native-stages.txt";stage=p.read_text()
            p.write_text(stage+stage.splitlines()[0]+"\n")
            with self.assertRaises(ValueError):verify_offline_journey(root)
            p.write_text(stage);hier=root/"diagnostic-offline-picker.txt";original=hier.read_text()
            hier.write_text(original.replace("com.google.android.documentsui","com.grapsee.notes"))
            with self.assertRaises(ValueError):verify_offline_journey(root)
            hier.write_text(original.replace(" visible=true "," visible=false "))
            with self.assertRaises(ValueError):verify_offline_journey(root)

    def test_full_pixel_content_rejects_white_black_nearblank_bars_only_and_transparency(self):
        evidence=png_pixels(synthetic_png(),891,1980,True)
        self.assertGreaterEqual(evidence["substantialColorBins"],12)
        for data in (synthetic_png(uniform=True), *(synthetic_png(kind=k) for k in ("white","near","bars-only","tiny-content","transparent"))):
            with self.assertRaises(ValueError):png_pixels(data,891,1980,True)

    def test_view_navigation_only_and_distinct_inventories(self):
        with tempfile.TemporaryDirectory(prefix="synthetic-offline-view-parser-") as d:
            root = Path(d); proof = self.fixture(root)
            earlier_file = root / "diagnostic-offline-attachment-notebook-before.json"
            earlier = json.loads(earlier_file.read_text())
            verified = verify_offline_journey(root)
            self.assertNotEqual(verified["attachmentNotebookSHA256"], verified["notebookSHA256"])
            for change in ({"viewedAt":102}, {"title":"Different note"}, {"updatedAt":99}):
                sample = json.loads(json.dumps(earlier))
                sample["notes"][0].update(change)
                raw=json.dumps(sample,separators=(",",":")).encode(); earlier_file.write_bytes(raw)
                same_inventory=dict(proof["attachmentPrivateBefore"], **{"files/notes-v1.json":sha(raw)})
                self.write_proof(root,dict(proof,attachmentNotebookSHA256=sha(raw),attachmentPrivateBefore=same_inventory,attachmentPrivateAfter=same_inventory))
                with self.assertRaises(ValueError):verify_offline_journey(root)

    def test_original_two_theme_receipt_and_offline_both_remain_mandatory(self):
        # Exercise the actual combined independent receipt CLI against only
        # temporary synthetic parser inputs, not captured native evidence.
        with tempfile.TemporaryDirectory(prefix="synthetic-combined-export-parser-") as d:
            root = Path(d); raw = root / "raw"; raw.mkdir()
            commit = "a"*40
            root.joinpath("build-proof.txt").write_text(f"sha={commit}\n")
            fixture_bytes = json.dumps({
                "notes": [{} for _ in range(30)],
                "deletedNotes": [{} for _ in range(4)],
                "revisions": [{} for _ in range(4)],
            }).encode()
            inventory = {"files/notes-v1.json":sha(fixture_bytes),
                         "files/editor-media/synthetic": "a"*64,
                         "preferences/grapsee.appearance":"b"*64,
                         "preferences/paper-profile":"c"*64}
            for theme in ("Light", "Dark"):
                p = raw/theme; p.mkdir()
                p.joinpath("status.txt").write_text("0\n")
                p.joinpath("test.log").write_text("SYNTHETIC PARSER INPUT\nOK (1 test)\n")
                for name in ("diagnostic-export-notebook-before.json", "diagnostic-export-actual.json"):
                    p.joinpath(name).write_bytes(fixture_bytes)
                p.joinpath("diagnostic-export-integrity.json").write_text(json.dumps({
                    "expectedSHA256":sha(fixture_bytes),"actualSHA256":sha(fixture_bytes),
                    "bytes":len(fixture_bytes),"explicitCancel":True,"actualVerified":True,
                    "nativeDestination":f"Grapsee-notebook-qa-{TOKEN}.json",
                    "privateBefore":inventory,"privateAfterCancel":inventory,"privateAfterSave":inventory,
                }))
                for name in ("native-cancel-picker","native-cancel-return","native-save-picker","native-exact-filename","native-verified-save"):
                    p.joinpath(f"diagnostic-{name}.png").write_bytes(synthetic_png())
            offline = raw/"offline-smoke"; offline.mkdir(); self.fixture(offline)
            script=Path(__file__).resolve().with_name("paper-d-local-export-receipt.py")
            def run():
                result=subprocess.run([sys.executable,str(script),str(root),"--commit",commit,"--run","synthetic-parser-only"],capture_output=True,text=True)
                receipt=json.loads(root.joinpath("receipt.json").read_text())
                self.assertFalse(receipt["canonicalReferenceCredit"])
                return result.returncode,receipt
            code, receipt=run()
            self.assertEqual(0,code);self.assertTrue(receipt["nativeFunctionalGate"])
            self.assertTrue(all(r["passed"] for r in receipt["results"]))
            self.assertTrue(receipt["offlineSmoke"]["passed"])
            # Losing either the offline proof or an original theme must fail.
            offline.joinpath("status.txt").write_text("1\n")
            code, receipt=run()
            self.assertNotEqual(0,code);self.assertFalse(receipt["nativeFunctionalGate"])
            self.assertTrue(all(r["passed"] for r in receipt["results"]))
            self.assertFalse(receipt["offlineSmoke"]["passed"])
            offline.joinpath("status.txt").write_text("0\n")
            raw.joinpath("Dark/status.txt").write_text("1\n")
            code, receipt=run()
            self.assertNotEqual(0,code);self.assertFalse(receipt["nativeFunctionalGate"])
            self.assertTrue(receipt["offlineSmoke"]["passed"])
            self.assertEqual([True,False],[r["passed"] for r in receipt["results"]])

if __name__ == "__main__":
    unittest.main()
