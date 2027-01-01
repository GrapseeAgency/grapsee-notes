"""Synthetic parser checks only; no native execution/receipt credit."""
import unittest,copy,base64,json,uuid
from paper_iphone_preset_owner_receipt import FIXTURE,expected_profiles,validate_drawing,validate_books,pixels
class PresetOwnerReceiptTest(unittest.TestCase):
    def fixture(self):
        original=['advanced-preset-card-advanced.custom.'+str(i) for i in range(4)];gone='advanced-preset-card-advanced.custom.9';ids=[p.removeprefix('advanced-preset-card-') for p in original];drawing=str(uuid.uuid4());title='Native static preview synthetic'
        profiles=[dict(copy.deepcopy(p),id=i) for i,p in zip(ids,expected_profiles()['profiles'])]
        doc=dict(id=drawing,title=title,schemaVersion=2,paperFeatures=['brush-preset-metadata'],brush=dict(toolId='pencil.mechanical',color='#1A8976',size=118.5,opacity=1),advancedBrushState=dict(custom=profiles,imported=[],selectedId=ids[0],draftSourceBrushId='advanced.mechanical-pencil',draftSettings={'size':118.5,'opacity':1},recent=ids,favorites=[]))
        return doc,dict(originalCardIDs=original,copyID=gone,title=title,expectedSize='119 px')
    def test_exact_positive_and_native_rounding(self):
        d,n=self.fixture();self.assertEqual(validate_drawing(d,n['originalCardIDs'],n['copyID'],n['title'],n['expectedSize'])['storedSize'],118.5)
        self.assertEqual(pixels('119 pixels'),119)
        for wrong in ('0119 px','119 px extra','x119 px','0 pixels','1.19 px'):
            with self.assertRaises(ValueError):pixels(wrong)
    def test_wrong_source_wrong_size_or_original_profile_rejected(self):
        d,n=self.fixture()
        mutations=[lambda x:x['advancedBrushState'].__setitem__('draftSourceBrushId','advanced.ink-brush'),lambda x:x['brush'].__setitem__('size',119),lambda x:x['advancedBrushState']['custom'][0]['settings'].__setitem__('size',6),lambda x:x['advancedBrushState']['custom'][0]['settings'].__setitem__('flow',0.11),lambda x:x['advancedBrushState']['recent'].append(n['copyID'].removeprefix('advanced-preset-card-'))]
        for change in mutations:
            x=copy.deepcopy(d);change(x)
            with self.assertRaises(ValueError):validate_drawing(x,n['originalCardIDs'],n['copyID'],n['title'],n['expectedSize'])
    def test_actual_attachment_identity_and_preserve_unrelated_fixture(self):
        d,n=self.fixture();base=dict(id=str(uuid.uuid4()),title='Native drawing test notebook',body='Disposable local creative workspace test.',attachments=[])
        old=dict(version=6,notes=[base],folders=[]);a=dict(id=d['id'],name=d['title']+'.gdraw',sourceKind='drawing',data=base64.b64encode(json.dumps(d).encode()).decode());new=dict(version=10,notes=[base,dict(id=d['id'],title=d['title'],attachments=[a])],folders=[])
        self.assertEqual(validate_books(old,new,n)['drawingID'],d['id'])
        for change in (lambda x:x['notes'][0].__setitem__('body','changed'),lambda x:x['notes'][1]['attachments'][0].__setitem__('id',str(uuid.uuid4())),lambda x:x.__setitem__('folders',[{'id':'other'}])):
            x=copy.deepcopy(new);change(x)
            with self.assertRaises(ValueError):validate_books(old,x,n)
if __name__=='__main__':unittest.main()
