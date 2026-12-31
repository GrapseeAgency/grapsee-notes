"""Synthetic receipt-only regression fixtures, no native claim. Actual approved
tiny source pack is read unchanged; all fake notebook/logs remain temporary."""
import base64,json,tempfile,unittest
from pathlib import Path
import paper_android_assets_receipt as r

class AssetReceiptTests(unittest.TestCase):
    def setUp(self):self.tmp=tempfile.TemporaryDirectory();self.d=Path(self.tmp.name)
    def tearDown(self):self.tmp.cleanup()
    def write(self,name,text):(self.d/name).write_text(text)
    def stage(self,theme="Light",kind="pack"):
        lines=[f"{100+i*2} actual {x}" for i,x in enumerate([f"native asset theme {theme} family paper",*r.STAGES[kind]])]
        self.write("diagnostic-asset-native-stages.txt","\n".join(lines)+"\n")
        self.write("native-logcat.txt","\n".join("I/PaperAssetNative( 48): "+x for x in lines)+"\n")
        return lines
    def test_exact_stage_and_log_link(self):
        lines=self.stage()
        self.assertEqual(r.stage_proof(self.d,"Light","pack")["process"],48)
        self.write("native-logcat.txt","\n".join("I/PaperAssetNative( 48): "+x for x in lines[:-1]))
        with self.assertRaises(ValueError):r.stage_proof(self.d,"Light","pack")
    def test_wrong_theme_and_extra_marker_fail(self):
        lines=self.stage()
        with self.assertRaises(ValueError):r.stage_proof(self.d,"Dark","pack")
        lines.append("300 actual synthetic extra operation")
        self.write("diagnostic-asset-native-stages.txt","\n".join(lines))
        self.write("native-logcat.txt","\n".join("I/PaperAssetNative( 48): "+x for x in lines))
        with self.assertRaises(ValueError):r.stage_proof(self.d,"Light","pack")
    def actual_pack(self):
        return (r.TOOL.parent/"android/app/src/androidTest/assets/paper-qa-coastal-two.gpaperpack").read_bytes()
    def test_real_reference_fixture_and_corruption(self):
        data=self.actual_pack();self.assertEqual(set(r.pack_data(data)),{r.PACK_STICKER[0],r.PACK_FOLDER[0]})
        with self.assertRaises(ValueError):r.pack_data(data[:-1]+bytes([data[-1]^1]))
    def synthetic_book(self):
        art=r.PACK_STICKER;image=r.pack_data(self.actual_pack())[art[0]]
        enc=base64.b64encode(image).decode()
        note={"id":r.NOTE,"stickerPlacements":[{"id":"00000000-0000-4000-8000-0000000000ab","centerX":.5,"centerY":.2,"width":.25,"rotationDegrees":0,
            "art":{"catalogId":art[0],"sha256":art[1],"title":art[3],"pixelWidth":art[2][0],"pixelHeight":art[2][1]}}]}
        notes=[note]+[{"id":f"00000000-0000-4000-8000-{n+100:012x}"} for n in range(16)]
        return {"version":11,"notes":notes,"folders":[{"id":"work"}],"stickerAssets":{art[1]:{"data":enc,"pixelWidth":art[2][0],"pixelHeight":art[2][1]}}}
    def test_dedup_materialize_and_orphan_rejected(self):
        obj=self.synthetic_book();book,notes,folders,table=r.notebook(json.dumps(obj).encode())
        row=r.materialize(notes[r.NOTE],table)[0]
        r.source_placement(row,r.PACK_STICKER,r.pack_data(self.actual_pack())[r.PACK_STICKER[0]])
        del obj["notes"][0]["stickerPlacements"]
        with self.assertRaises(ValueError):r.notebook(json.dumps(obj).encode())
    def test_missing_inline_and_wrong_digest_rejected(self):
        for kind in ("missing","inline","digest"):
            obj=self.synthetic_book()
            if kind=="missing":del obj["stickerAssets"]
            elif kind=="inline":obj["notes"][0]["stickerPlacements"][0]["art"]["data"]="bad"
            else:obj["stickerAssets"][r.PACK_STICKER[1]]["data"]="YmFk"
            with self.assertRaises(ValueError):r.notebook(json.dumps(obj).encode())
    def guest(self):
        label="Light-pack";theme,method=r.CASES[label]
        f=dict(avd="paper-android-assets-"+label,serial="emulator-5556",pid="12345",bootId="00000000-0000-4000-8000-000000000005",sdk="35",boot="1",size="Override size: 891x1980",density="Override density: 360",font="1.0",fingerprint="google/sdk_gphone64_x86_64",night="Night mode: no")
        read="".join(f"{k}={v}\n" for k,v in f.items())
        for phase in ("preflight","postflight"):self.write(phase+".txt",read)
        self.write("instrument-request.txt",f"method={method}\ntheme={theme}\n")
        self.write("preinstall-packages.txt","")
        for a,pkg in (("app","com.grapsee.notes"),("test","com.grapsee.notes.test")):
            self.write(f"install-{a}.txt","Success\n")
            self.write(f"{a}-path.txt",f"package:/data/app/~~abc/{pkg}-xyz/base.apk\n")
        for phase in ("before","after-teardown"):self.write(f"adb-devices-{phase}.txt","List of devices attached\n")
        focus="  mCurrentFocus=Window{5d63ca3 u0 com.google.android.apps.nexuslauncher/com.google.android.apps.nexuslauncher.NexusLauncherActivity}"
        self.write("launcher-focus.txt","".join(phase+" "+focus+"\n" for phase in ("before-viewport","after-install") for _ in range(3)))
        self.write("teardown.txt",f"avd={f['avd']}\npid={f['pid']}\nbootId={f['bootId']}\nprocessExited=true\nserialAbsent=true\navdDeleteSucceeded=true\navdDirectoryAbsent=true\navdIniAbsent=true\n")
        for name in ("instrument-status","runner-status","native-private-before-status"):self.write(name+".txt","0\n")
        self.write("avd-delete.txt","")
        self.write("test.log",r.OWNER+":.\nTime: 2.1\nOK (1 test)\n")
        return label,f
    def test_guest_strict_and_teardown_rejected(self):
        label,f=self.guest();self.assertEqual(r.verify_guest(self.d,label),f)
        self.write("teardown.txt","processExited=true\n")
        with self.assertRaises(ValueError):r.verify_guest(self.d,label)
    def test_guest_actual_native_success_required(self):
        label,_=self.guest();self.write("test.log",r.OWNER+":.\n")
        with self.assertRaises(ValueError):r.verify_guest(self.d,label)
    def test_same_notebook_raw_not_enough_when_unrelated_changed(self):
        with self.assertRaises(ValueError):r.unchanged({"title":"Actual","attachments":[]},{"title":"Actual","attachments":["wrong"]})
        r.unchanged({"title":"Actual","viewedAt":1},{"title":"Actual","viewedAt":2},("viewedAt",))

if __name__=="__main__":unittest.main()
