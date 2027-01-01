"""Pure negative/positive structural tests only; never native evidence."""
import base64,copy,unittest,unicodedata
from pathlib import Path
from paper_iphone_artwork_extra_receipt import check_new_folder,check_photo,check_media_owner,TITLE
from paper_iphone_assets_receipt import FOLDER,COVER,NOTE,TOOL

A="a"*64;B="b"*64;C="c"*64
NEW="00000000-0000-4000-8000-000000000181"
HANDOFF="00000000-0000-4000-8000-000000000182"

def art(expected):
    src=TOOL.parent/"ios/App/PaperAssets/starter/art"/(expected[1]+".png")
    return dict(data=base64.b64encode(src.read_bytes()).decode(),width=expected[2][0],height=expected[2][1],mimeType="image/png")

def book():
    body="January release\nOriginal prose\nBefore we ship\n- [ ] Choose the launch cover"
    note=dict(id=NOTE,title="Product Roadmap",body=body,kind="checklist",pinned=True,tags=["launch"],
      folderId="work",paperCoverIndex=5,richVersion=1,richRuns=[dict(start=0,end=14,key="bold",value="true")],
      attachments=[dict(id="synthetic-test-only",name="Launch brief.pdf",data="AA==",sourceKind="file",addedAt=0)],updatedAt=0)
    notes=[note]+[dict(id=f"00000000-0000-4000-8000-{i:012x}",title=str(i),body="") for i in range(3,19)]
    return dict(version=9,notes=notes,folders=[dict(id=f,name=f.title(),art=i) for i,f in enumerate(("work","personal","journal","ideas","study","travel"))],
      tags=[],collections=[],revisions=[],recentSearches=[])

def folders():
    initial=book();final=copy.deepcopy(initial);final["version"]=11
    final["folders"].append(dict(id=NEW,name=TITLE,art=0,catalogArtworkID=FOLDER[0],catalogArtworkSHA256=FOLDER[1],customCover=art(FOLDER)))
    return {A:initial,B:final}

def photo():
    initial=book();saved=copy.deepcopy(initial);current=saved["notes"][0]
    current.pop("paperCoverIndex");current["customCover"]=art(COVER);current["updatedAt"]=1
    saved["revisions"]=[dict(id="pure-revision",note=copy.deepcopy(initial["notes"][0]),capturedAt=1)]
    draft=copy.deepcopy(current);draft["original"]=copy.deepcopy(current)
    draft["body"]=draft["body"].replace("- [ ] Choose the launch cover","- [x] Choose the launch cover")
    draft["storedRichRuns"]=draft.pop("richRuns");draft["favorite"]=False;draft["archived"]=False
    checkpoint=dict(version=6,checkpoint=dict(id=HANDOFF,kind="cover",draft=draft))
    docs={A:initial,B:saved};rows=[dict(notebookSHA256=A,pid=100,mediaSHA256=None),
       dict(notebookSHA256=B,pid=100,mediaSHA256=C),dict(notebookSHA256=B,pid=100,mediaSHA256=C),
       dict(notebookSHA256=B,pid=100,mediaSHA256=None),dict(notebookSHA256=B,pid=None,mediaSHA256=None),
       dict(notebookSHA256=B,pid=101,mediaSHA256=None)]
    for index,row in enumerate(rows):row["monotonicNs"]=index*1_000_000_000
    return docs,rows,{C:checkpoint}

class TestSupplementalPure(unittest.TestCase):
    def test_exact_folder_append(self):
        self.assertEqual(check_new_folder(folders(),[A,B],B)["id"],NEW)
    def test_folder_no_mutation_of_prior_rows(self):
        d=folders();d[B]["folders"][0]["name"]="Wrong"
        with self.assertRaises(ValueError):check_new_folder(d,[A,B],B)
    def test_folder_wrong_art_and_schema_rejected(self):
        d=folders();d[B]["folders"][-1]["catalogArtworkSHA256"]="f"*64
        with self.assertRaises(ValueError):check_new_folder(d,[A,B],B)
        d=folders();d[B]["version"]=10
        with self.assertRaises(ValueError):check_new_folder(d,[A,B],B)
    def test_folder_cancel_cannot_hide_another_committed_identity(self):
        d=folders();reverted=copy.deepcopy(d[A]);d[C]=reverted
        with self.assertRaises(ValueError):check_new_folder(d,[A,B,C],C)
    def test_folder_nonidentical_unicode_scalars_rejected(self):
        d=folders();n=unicodedata.normalize("NFC",TITLE)
        self.assertNotEqual(n,TITLE);d[B]["folders"][-1]["name"]=n
        with self.assertRaises(ValueError):check_new_folder(d,[A,B],B)
    def test_folder_unrelated_absent_vs_null_rejected(self):
        d=folders();d[B]["unexpectedSparseField"]=None
        with self.assertRaises(ValueError):check_new_folder(d,[A,B],B)
    def test_folder_original_note_mutation_rejected(self):
        d=folders();d[B]["notes"][0]["body"]+=" changed"
        with self.assertRaises(ValueError):check_new_folder(d,[A,B],B)
    def test_exact_current_protected_cover_and_unsaved_task(self):
        docs,rows,media=photo();self.assertEqual(check_photo(docs,[A,B],B,rows,media),(C,100))
    def test_reject_wrong_owner_and_data(self):
        docs,_,media=photo();m=media[C];m["checkpoint"]["draft"]["id"]=NEW
        with self.assertRaises(ValueError):check_media_owner(m,docs[B]["notes"][0])
        docs,_,media=photo();m=media[C];m["checkpoint"]["draft"]["body"]+=" extra"
        with self.assertRaises(ValueError):check_media_owner(m,docs[B]["notes"][0])
    def test_reject_stale_or_missing_cleanup(self):
        docs,rows,media=photo();rows.pop(3)
        with self.assertRaises(ValueError):check_photo(docs,[A,B],B,rows,media)
        docs,rows,media=photo();rows[2]["pid"]=102
        with self.assertRaises(ValueError):check_photo(docs,[A,B],B,rows,media)
    def test_reject_actual_committed_unsaved_task(self):
        docs,rows,media=photo()
        docs[B]["notes"][0]["body"]=media[C]["checkpoint"]["draft"]["body"]
        with self.assertRaises(ValueError):check_photo(docs,[A,B],B,rows,media)
    def test_reject_extra_revision_or_imported_art(self):
        docs,rows,media=photo();docs[B]["revisions"].append(copy.deepcopy(docs[B]["revisions"][0]))
        with self.assertRaises(ValueError):check_photo(docs,[A,B],B,rows,media)
        docs,rows,media=photo();media[C]["version"]=8
        with self.assertRaises(ValueError):check_photo(docs,[A,B],B,rows,media)


class TestSupplementalSealPure(unittest.TestCase):
    """Only orchestration negatives; mocks are never native evidence."""
    def test_missing_real_source_or_build_never_passes(self):
        from tempfile import TemporaryDirectory
        import paper_iphone_artwork_extra_receipt as r
        with TemporaryDirectory() as td:
            x=r.seal(Path(td),"a"*40)
        self.assertFalse(x["gatePassed"])
        self.assertEqual(set(x["cases"]),set(r.LABELS))
        self.assertTrue(all(not v["passed"] for v in x["cases"].values()))
        self.assertEqual(x["canonicalFrames"],0)
        self.assertFalse(x["filesPickerSelection"])

    def test_actual_case_failure_or_reused_guest_fail_closed(self):
        from unittest.mock import patch
        from tempfile import TemporaryDirectory
        import paper_iphone_artwork_extra_receipt as r
        from uuid import uuid4
        with TemporaryDirectory() as td:
            d=Path(td);m={"revision":"a"*40}
            for name in ("source-manifest-after-cases.json","source-manifest-before.json"):
                (d/name).write_text(__import__("json").dumps(m))
            ids={label:str(uuid4()) for label in r.LABELS}
            def fake_case(_directory,label,_build):
                return dict(passed=True,guest={"udid":ids[label]})
            def failed_case(directory,label,build):
                if label==r.LABELS[-1]:raise ValueError("fake missing case proof")
                return fake_case(directory,label,build)
            with patch.object(r,"verify_source",return_value={"pure-test":1}),patch.object(r,"verify_extra_build",return_value={"pure-test":True}):
                with patch.object(r,"verify_case",side_effect=failed_case):
                    x=r.seal(d,"a"*40)
                    self.assertFalse(x["gatePassed"])
                    self.assertFalse(x["cases"][r.LABELS[-1]]["passed"])
                ids[r.LABELS[-1]]=ids[r.LABELS[0]]
                with patch.object(r,"verify_case",side_effect=fake_case):
                    x=r.seal(d,"a"*40)
                    self.assertFalse(x["gatePassed"])
                    self.assertIn("Actual guest reused",x["errors"])
                # A real recorded source-after mismatch blocks even a
                # synthetic mock of the individual case verifier.
                (d/"source-manifest-after-cases.json").write_text("{}")
                with patch.object(r,"verify_case",side_effect=fake_case) as check:
                    x=r.seal(d,"a"*40)
                    self.assertFalse(x["gatePassed"])
                    check.assert_not_called()

if __name__=="__main__":unittest.main()
