"""Pure synthetic verifier tests; never native, actual artwork bytes are only
the authorized source fixtures for hash/dimension checks."""
import base64,copy,hashlib,json,tempfile,unittest,uuid
from pathlib import Path
from unittest.mock import patch
import paper_iphone_assets_receipt as r
from paper_iphone_assets_observer import collect_exports,EXPORTS

class AssetReceiptTests(unittest.TestCase):
    def setUp(self):self.t=tempfile.TemporaryDirectory();self.d=Path(self.t.name)
    def tearDown(self):self.t.cleanup()
    def put(self,name,data): (self.d/name).write_bytes(data)
    def test_geometry_exact_swift_rounding_and_strict_readout(self):
        p={"centerX":.505,"centerY":.125,"width":.255,"rotationDegrees":-14.5}
        self.assertEqual(r.geometry_label(p),"X 51%, Y 13%, width 26%, rotation -15°")
        self.assertEqual(r.geom_parts(r.geometry_label(p)),(51,13,26,-15))
        with self.assertRaises(ValueError):r.geom_parts("X 51% Y 13% width 26% rotation -15°")
        with self.assertRaises(ValueError):r.geometry_label({**p,"centerX":float("nan")})
    def fixture_book(self):
        art={}
        table={}
        for e in (r.WINTER,r.MARINE):
            # Actual source bytes, not a native screenshot or generated art.
            raw=(r.TOOL.parent/"ios/App/PaperAssets/starter/art"/(e[1]+".png")).read_bytes()
            self.assertEqual(hashlib.sha256(raw).hexdigest(),e[1])
            payload=dict(data=base64.b64encode(raw).decode(),pixelWidth=e[2][0],pixelHeight=e[2][1]);table[e[1]]=payload
            art[e[0]]=dict(catalogId=e[0],title=e[3],sha256=e[1],pixelWidth=e[2][0],pixelHeight=e[2][1])
        note={"id":r.NOTE,"title":"synthetic pure verifier only","stickerPlacements":[
          dict(id=str(uuid.uuid4()),art=art[r.WINTER[0]],centerX=.5,centerY=.2,width=.25,rotationDegrees=0),
          dict(id=str(uuid.uuid4()),art=art[r.MARINE[0]],centerX=.5,centerY=.5,width=.25,rotationDegrees=0)]}
        return dict(version=11,notes=[note],stickerAssets=table),note
    def test_actual_source_exact_materialization_and_negative_table(self):
        book,note=self.fixture_book()
        placements=r.materialized(book,note);self.assertEqual(len(placements),2)
        for x,e in zip(placements,(r.WINTER,r.MARINE)):
            raw=r.exact_png(x["art"]["data"],e);r.committed_art(raw,e)
            corrupt=raw[:-1]+bytes([raw[-1]^1])
            with self.assertRaises(ValueError):r.exact_png(base64.b64encode(corrupt).decode(),e)
        for kind in ("missing","orphan","inline","duplicate","dimensions"):
            bad=copy.deepcopy(book);n=bad["notes"][0]
            if kind=="missing":del bad["stickerAssets"][r.WINTER[1]]
            if kind=="orphan":n["stickerPlacements"].pop()
            if kind=="inline":n["stickerPlacements"][0]["art"]["data"]=book["stickerAssets"][r.WINTER[1]]["data"]
            if kind=="duplicate":n["stickerPlacements"][1]["id"]=n["stickerPlacements"][0]["id"]
            if kind=="dimensions":n["stickerPlacements"][0]["art"]["pixelWidth"]+=1
            with self.assertRaises(ValueError,msg=kind):r.materialized(bad,n)
    def test_actual_unrelated_note_and_exact_attachment_must_not_change(self):
        a=dict(title="A",body="actual synthetic",attachments=[{"data":"original bytes"}],updatedAt=1)
        r.original_note_unchanged(a,{**a,"updatedAt":2,"stickerPlacements":[1]},allowed=("stickerPlacements",))
        with self.assertRaises(ValueError):r.original_note_unchanged(a,{**a,"body":"different"},allowed=("stickerPlacements",))
        with self.assertRaises(ValueError):r.original_note_unchanged(a,{**a,"attachments":[{"data":"other bytes"}]})
    def test_distinct_observed_process_order_requires_actual_absent_interval(self):
        rows=[{"pid":12},{"pid":12},{"pid":None},{"pid":15},{"pid":None},{"pid":18}]
        self.assertEqual(r.prove_process(rows,[12,15,18]),[12,15,18])
        with self.assertRaises(ValueError):r.prove_process([{"pid":12},{"pid":15}],[12,15])
        with self.assertRaises(ValueError):r.prove_process(rows,[12,15,15])
        with self.assertRaises(ValueError):r.prove_process(rows,[12,99])
    def test_strict_exact_original_package_attachment(self):
        stem="diagnostic-paper-selected-pack-source";name=stem+"_0_AAAAAAAA-0000-4000-8000-000000000000.data"
        self.put("actual.data",b"synthetic unit test only")
        def manifest(rows):self.put("manifest.json",json.dumps([{"attachments":rows}]).encode())
        row={"suggestedHumanReadableName":name,"exportedFileName":"actual.data"}
        manifest([row]);self.assertEqual(r.package_attachment(self.d,stem),b"synthetic unit test only")
        for bad in ({**row,"suggestedHumanReadableName":stem+"-other"},{"suggestedHumanReadableName":name,"exportedFileName":"../actual.data"}):
            manifest([bad]);self.assertRaises(ValueError,r.package_attachment,self.d,stem)
        manifest([row,row]);self.assertRaises(ValueError,r.package_attachment,self.d,stem)
    def test_selected_pack_exact_sdk_compatible_available_runtime_and_destination(self):
        device="com.apple.CoreSimulator.SimDeviceType.iPhone-16"
        devices={"devicetypes":[{"identifier":device,"name":"iPhone 16"}]}
        def runtime(version,available=True):
            return {"identifier":"com.apple.CoreSimulator.SimRuntime.iOS-"+version.replace(".","-"),"version":version,"isAvailable":available}
        runs={"runtimes":[runtime("26.2"),runtime("18.5"),runtime("18.5.1"),runtime("18.5.2",False),runtime("18.4")]}
        self.assertEqual(r.supported_pack_device("18.5\n",devices,runs),(device,runtime("18.5.1")["identifier"]))
        for wrong in ({"runtimes":[runtime("26.2"),runtime("18.5",False)]},
            {"runtimes":[runtime("18.5"),runtime("18.5")]},
            {"runtimes":[{**runtime("18.5"),"identifier":runtime("26.2")["identifier"]}]}):
            with self.assertRaises(ValueError):r.supported_pack_device("18.5",devices,wrong)
        with self.assertRaises(ValueError):r.supported_pack_device("18.5",{"devicetypes":[]},runs)
        udid=str(uuid.uuid4()).upper()
        heading='Available destinations for the "NotesCore" scheme:\n'
        row='{ platform:iOS Simulator, id:'+udid+', OS:18.5.1, name:iPhone 16 }\n'
        self.assertEqual(r.actual_pack_destination(heading+row,udid,"18.5")["id"],udid)
        for wrong in (heading+row.replace("18.5.1","26.2"),heading+row.replace("iPhone 16","iPhone 15"),
            heading+row+row,'Ineligible destinations for the "NotesCore" scheme:\n'+row,
            heading+'{ platform:iOS Simulator, id:dvtdevice-DVTiOSDeviceSimulatorPlaceholder-iphonesimulator:placeholder, name:Any iOS Simulator Device }\n'):
            with self.assertRaises(ValueError):r.actual_pack_destination(wrong,udid,"18.5")
    def test_observer_only_exact_unique_regular_exports(self):
        container=self.d/"app";tmp=container/"tmp";tmp.mkdir(parents=True)
        out=self.d/"evidence";out.mkdir();folder=tmp/str(uuid.uuid4());folder.mkdir()
        original={k:(k+" synthetic fixture only").encode() for k in EXPORTS}
        for k,v in original.items():(folder/k).write_bytes(v)
        (folder/"other private file.txt").write_text("never observed")
        captured={};collect_exports(container,out,captured)
        self.assertEqual(set(captured),set(EXPORTS))
        self.assertEqual({p.name for p in out.iterdir()},set(EXPORTS.values()))
        for k,v in original.items():
            self.assertEqual((out/EXPORTS[k]).read_bytes(),v);self.assertEqual((folder/k).read_bytes(),v)
        another=tmp/str(uuid.uuid4());another.mkdir();(another/"Product Roadmap.pdf").write_bytes(b"duplicate")
        with self.assertRaisesRegex(ValueError,"Ambiguous"):collect_exports(container,out,{})
        (another/"Product Roadmap.pdf").unlink();(folder/"Product Roadmap.pdf").unlink()
        (folder/"Product Roadmap.pdf").symlink_to(folder/"other private file.txt")
        with self.assertRaisesRegex(ValueError,"Unsafe"):collect_exports(container,out,{})
if __name__=="__main__":unittest.main()
