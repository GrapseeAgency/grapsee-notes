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
    def test_actual_unique_loaded_cover_preview_and_current_visible_source(self):
        from unittest.mock import patch
        node=dict(actualNodeId=77,actualBoundsInRoot="Rect.fromLTRB(0.0, 10.0, 100.0, 130.0)",actualBoundsInWindow="Rect.fromLTRB(20.0, 30.0, 120.0, 150.0)",actualSemanticWidth=100,actualSemanticHeight=120,actualDisplayed=True,actualContentDescription=["Chosen photo"])
        data=dict(actualCount=1,actualNodes=[node],actualRootPackage="com.grapsee.notes",actualDraftId="00000000-0000-4000-8000-000000000001",actualCandidateRevision=3,actualCandidateSHA256=r.COVER[1]);name="diagnostic-catalog-cover-preview-second-loaded.json"
        self.write(name,json.dumps(data));self.write("diagnostic-system-catalog-cover-second-loaded.txt","NONCANONICAL genuine native system window.\nPackage=com.grapsee.notes\nandroid.widget.ImageView ID=paper-cover-preview text=null desc=Chosen photo bounds=[20,30][120,150] visible=true clickable=false editable=false\n");self.write("diagnostic-system-catalog-cover-pending.txt","Package=com.grapsee.notes\n")
        with patch.object(r,"app_capture",return_value={"syntheticOnly":True}):self.assertEqual(r.actual_loaded_cover_preview(self.d)["actualNativeNode"],77)
        data["actualCount"]=2;self.write(name,json.dumps(data))
        with self.assertRaisesRegex(ValueError,"single cover"):r.actual_loaded_cover_preview(self.d)
        data["actualCount"]=1;data["actualCandidateSHA256"]="a"*64;self.write(name,json.dumps(data))
        with self.assertRaisesRegex(ValueError,"single cover"):r.actual_loaded_cover_preview(self.d)
        data["actualCandidateSHA256"]=r.COVER[1];self.write(name,json.dumps(data));self.write("diagnostic-system-catalog-cover-pending.txt","Could not apply this cover. Your choices are kept.\n")
        with self.assertRaisesRegex(ValueError,"false current error"):r.actual_loaded_cover_preview(self.d)
        self.write("diagnostic-system-catalog-cover-pending.txt","Package=com.grapsee.notes\n");data["actualNodes"][0]["actualBoundsInRoot"]="Rect.fromLTRB(0.0, 10.0, 99.0, 80.0)";self.write(name,json.dumps(data))
        with self.assertRaisesRegex(ValueError,"bounds clipped"):r.actual_loaded_cover_preview(self.d)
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
        for name in ("instrument-status","runner-status","native-private-before-status","native-log-status"):self.write(name+".txt","0\n")
        self.write("avd-delete.txt","")
        self.write("preflight-attempt.txt","1\n")
        self.write("boot-identity.txt","".join(f"{k}={f[k]}\n" for k in ("avd","serial","pid","bootId","sdk","boot")))
        self.write("test.log",r.OWNER+":.\nTime: 2.1\nOK (1 test)\n")
        return label,f
    def test_guest_strict_and_teardown_rejected(self):
        label,f=self.guest();self.assertEqual(r.verify_guest(self.d,label),f)
        self.write("teardown.txt","processExited=true\n")
        with self.assertRaises(ValueError):r.verify_guest(self.d,label)
    def test_guest_actual_native_success_required(self):
        label,_=self.guest();self.write("test.log",r.OWNER+":.\n")
        with self.assertRaises(ValueError):r.verify_guest(self.d,label)
    def test_actual_measured_query_and_cover_targets(self):
        target=dict(actualNodeId=20,actualWidthPx=330,actualHeightPx=108,actualSemanticWidthPx=330,actualSemanticHeightPx=108,actualDensity=2.25,actualEnabled=True)
        other=dict(target,actualNodeId=21)
        query=dict(actualSearch="Sticker",actualResult="Stickers",actualQueryTarget=target,actualResultTarget=other,actualStickerPickerPresent=True,actualRootImeObservedAndDismissed=True,actualDraftAndNotebookUnchangedWhileTyping=True)
        name="diagnostic-asset-sticker-command-query.json"
        self.write(name,json.dumps([query]));self.assertEqual(r.actual_sticker_query(self.d,1)[0]["query"]["heightDp"],48)
        query["actualQueryTarget"]=dict(target,actualHeightPx=62,actualSemanticHeightPx=62)
        self.write(name,json.dumps([query]))
        with self.assertRaisesRegex(ValueError,"full48"):r.actual_sticker_query(self.d,1)
        # Synthetic-only hierarchy + PNG exercising the independent physical
        # bounds parser. No native evidence or current app result.
        import struct,zlib
        def chunk(t,v):return struct.pack(">I",len(v))+t+v+struct.pack(">I",zlib.crc32(t+v)&0xffffffff)
        row=b"\0"+b"".join(bytes((i%250,(2*i)%251,(3*i)%249)) for i in range(891))
        png=b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",891,1980,8,2,0,0,0))+chunk(b"IDAT",zlib.compress(row*1980))+chunk(b"IEND",b"")
        self.write("diagnostic-system-actual-cover-list-browse-target.txt","NONCANONICAL genuine native system window.\nPackage=com.grapsee.notes\nandroid.view.View bounds=[100,1300][430,1408] visible=true clickable=true\n  android.widget.TextView text=Browse more notebook covers desc=null bounds=[110,1320][420,1380] visible=true clickable=false\n")
        (self.d/"diagnostic-system-actual-cover-list-browse-target.png").write_bytes(png)
        c=dict(actualOwningCoverList=True,actualPhysicalSwipes=3,actualBrowseTarget=other,actualCoverPickerPresent=True,
               actualNativeScreenBounds=[100,1300,430,1408],actualNativeWindowBounds=[0,0,891,1980],
               actualSafeDisplayBounds=[0,112,891,1914],actualPhysicalDisplayBounds=[0,0,891,1980])
        name="diagnostic-asset-cover-list-browse.json";self.write(name,json.dumps(c));self.assertEqual(r.actual_cover_browse(self.d)["physicalSwipes"],3)
        for k,v in (("actualPhysicalSwipes",0),("actualNativeWindowBounds",[0,112,891,2092]),
                    ("actualNativeScreenBounds",[100,1957,430,2065]),("actualNativeScreenBounds",[100,1300,430,1354])):
            bad=dict(c);bad[k]=v;self.write(name,json.dumps(bad))
            with self.assertRaises(ValueError):r.actual_cover_browse(self.d)
        self.write(name,json.dumps(c))
        self.write("diagnostic-system-actual-cover-list-browse-target.txt","NONCANONICAL genuine native system window.\nPackage=com.grapsee.notes\nandroid.view.View bounds=[100,1300][430,1408] visible=false clickable=true\n  android.widget.TextView text=Browse more notebook covers desc=null bounds=[110,1320][420,1380] visible=true clickable=false\n")
        with self.assertRaises(ValueError):r.actual_cover_browse(self.d)
    def test_appearance_queries_require_exact_current_owner_and_one_root_ime_replacement(self):
        target=dict(actualNodeId=20,actualWidthPx=330,actualHeightPx=108,actualSemanticWidthPx=330,actualSemanticHeightPx=108,actualDensity=2.25,actualEnabled=True)
        result=dict(target,actualNodeId=21)
        data=[]
        for role,query,ident in [("folder","Paraglider over hills","sheet:903aec28b86ec79efd0be145578dad8611fe5f23582605ca964817aaf67148f1:r01c01")]*3+[("cover","Winter fir tree with snow","covers:cv-0168")]*2:
            data.append(dict(actualRole=role,actualQuery=query,actualCatalogueId=ident,actualQueryTarget=target,actualResultTarget=result,
                actualRootImeBeforeInput=True,actualFocusedBeforeInput=True,actualReplacementCount=1,actualTextBeforeBack=query,
                actualRootImeBeforeBack=True,actualBackSent=True,actualTextAfterBack=query,actualCurrentOwnerAndDraftAndRawNotebookUnchanged=True))
        name="diagnostic-asset-appearance-search.json";self.write(name,json.dumps(data));self.assertEqual(len(r.actual_appearance_query(self.d)),5)
        for k,v in (("actualReplacementCount",2),("actualRootImeBeforeInput",False),("actualFocusedBeforeInput",False),
                    ("actualTextBeforeBack",""),("actualTextAfterBack",""),("actualBackSent",False),
                    ("actualCurrentOwnerAndDraftAndRawNotebookUnchanged",False)):
            bad=[dict(x) for x in data];bad[2][k]=v;self.write(name,json.dumps(bad))
            with self.assertRaises(ValueError):r.actual_appearance_query(self.d)
    def test_targeted_appearance_receipt_cannot_pass_full_scope(self):
        r1=r.seal(self.d,"a"*40,True)
        self.assertEqual(set(r1["cases"]),{"Light-appearance","Dark-appearance"})
        self.assertFalse(r1["fullArtworkGate"]);self.assertFalse(r1["gatePassed"])
        r2=r.seal(self.d,"a"*40)
        self.assertEqual(set(r2["cases"]),set(r.CASES));self.assertNotIn("fullArtworkGate",r2)
    def test_actual_storage_trace_requires_true_payload_rejection_commit_and_same_process(self):
        capacity=dict(actualSdk=35,actualPrivateDirectory=True,actualJavaGetFileStoreSecurityException=True,actualStatFsAvailableBytes=12_000_000)
        self.write("diagnostic-asset-pack-private-storage-capacity.json",json.dumps(capacity))
        events=[(1,x) for x in r.PACK_CORRUPT]+[(2,x) for x in r.PACK_VALID]
        def logs(events,pid=48):
            self.write("asset-pack-debug-logcat.txt","".join(f"I/PaperAssetPackDebug( {pid}): request={request} step={i+1} {value}\n" for i,(request,value) in enumerate(events)))
        logs(events);self.assertEqual(r.actual_pack_storage(self.d,48)["process"],48)
        perm=[(q,"FAILED STORAGE_PREPARATION PERMISSION" if x=="FAILED PAYLOAD_VALIDATION IO" else x) for q,x in events];logs(perm)
        with self.assertRaisesRegex(ValueError,"rejection versus valid"):r.actual_pack_storage(self.d,48)
        logs(events[:-1])
        with self.assertRaises(ValueError):r.actual_pack_storage(self.d,48)
        logs(events,49)
        with self.assertRaisesRegex(ValueError,"same native process"):r.actual_pack_storage(self.d,48)
    def test_actual_first_retry_requires_separate_proof(self):
        label,_=self.guest();self.write("preflight-attempt.txt","2\n")
        with self.assertRaisesRegex(ValueError,"first external preflight"):r.verify_guest(self.d,label)
        label,_=self.guest();self.write("native-log-status.txt","1\n")
        with self.assertRaisesRegex(ValueError,"wrapper log status"):r.verify_guest(self.d,label)
    def test_same_notebook_raw_not_enough_when_unrelated_changed(self):
        with self.assertRaises(ValueError):r.unchanged({"title":"Actual","attachments":[]},{"title":"Actual","attachments":["wrong"]})
        r.unchanged({"title":"Actual","viewedAt":1},{"title":"Actual","viewedAt":2},("viewedAt",))

if __name__=="__main__":unittest.main()
