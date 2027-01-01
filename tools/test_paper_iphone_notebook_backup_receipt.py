"""Pure synthetic receipt parser tests only, never actual Files/Simulator credit."""
import json,uuid,unittest
from paper_iphone_notebook_backup_receipt import original_notebook,readback_status,CANCEL,VERIFIED,UNVERIFIED
class BackupReceiptTests(unittest.TestCase):
    def fixture(self):
        notes=[dict(id=str(uuid.uuid4()),title='Synthetic',attachments=[],archived=i<6) for i in range(29)]+[dict(id='00000000-0000-4000-8000-000000000002',title='Product Roadmap',attachments=[dict(name='Current launch.txt')],archived=False)]
        return json.dumps(dict(version=10,notes=notes,deletedNotes=[{}]*4,revisions=[{}]*4,folders=[dict(id=x) for x in ('work','personal','journal','ideas','study','travel')])).encode()
    def test_exact_original_and_no_canonical_shape_credit(self):
        before=self.fixture();self.assertTrue(original_notebook(before,before)['originalBytesIndependentlyUnchanged'])
        with self.assertRaises(ValueError):original_notebook(before,before+b' ')
        with self.assertRaises(ValueError):original_notebook(b'{}',b'{}')
    def test_cancel_and_verified_vs_unverified_distinct(self):
        self.assertFalse(readback_status('cancel',{'receipt':CANCEL})['providerReportedSaved'])
        self.assertTrue(readback_status('local',{'receipt':VERIFIED,'appReadbackVerified':'true','providerReportedSaved':'true'})['appReadbackVerified'])
        self.assertFalse(readback_status('local',{'receipt':UNVERIFIED,'appReadbackVerified':'false','providerReportedSaved':'true'})['appReadbackVerified'])
        self.assertFalse(readback_status('local',{'receipt':VERIFIED,'appReadbackVerified':'true','providerReportedSaved':'true'})['independentExternalBytesVerified'])
        with self.assertRaises(ValueError):readback_status('local',{'receipt':UNVERIFIED,'appReadbackVerified':'true','providerReportedSaved':'true'})
        with self.assertRaises(ValueError):readback_status('local',{'receipt':CANCEL,'appReadbackVerified':'false','providerReportedSaved':'true'})
if __name__=='__main__':unittest.main()
