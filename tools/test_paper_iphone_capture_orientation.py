"""Synthetic matcher regression only; no native acceptance."""
import struct
import tempfile
from pathlib import Path
import unittest
import zlib
from paper_iphone_capture_orientation import inspect_png,native_landscape_dimensions

def chunk(kind,payload):
    return struct.pack(">I",len(payload))+kind+payload+struct.pack(">I",zlib.crc32(kind+payload)&0xffffffff)
def exif(value,duplicate=False):
    entries=[struct.pack("<HHIHH",274,3,1,value,0)]*(2 if duplicate else 1)
    return b"II"+struct.pack("<HIH",42,8,len(entries))+b"".join(entries)+struct.pack("<I",0)
def png(w,h,metadata=()):
    return b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",w,h,8,2,0,0,0))+b"".join(chunk(b"eXIf",x) for x in metadata)+chunk(b"IDAT",zlib.compress((b"\0"+b"\xff"*(w*3))*h))+chunk(b"IEND",b"")
class OrientationTest(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.root=Path(self.tmp.name)
        self.image=self.root/"original.png";self.h=self.root/"hierarchy.txt"
    def tearDown(self):self.tmp.cleanup()
    def window(self,w=852,h=393,extra="",prefix=""):
        self.h.write_text(prefix+"Attributes: Application, 0x12, pid: 123, label: 'Grapsee Notes'\nElement subtree:\n  Window (Main), 0x34, {{0.0, 0.0}, {"+str(w)+", "+str(h)+"}}\n"+extra)
    def test_native_exact_rotation_and_preserved_bytes(self):
        self.window()
        for o in (6,8):
            data=png(1178,2556,[exif(o)]);self.image.write_bytes(data)
            w,h,meta=native_landscape_dimensions(self.image,self.h)
            self.assertEqual((w,h),(2556,1178));self.assertEqual(meta["nativeExifOrientation"],o)
            self.assertEqual((meta["encodedWidth"],meta["encodedHeight"]),(1178,2556))
            self.assertEqual(self.image.read_bytes(),data)
    def test_already_landscape_unturned_accepted(self):
        self.window()
        for metadata in ([],[exif(1)]):
            self.image.write_bytes(png(2556,1178,metadata))
            self.assertEqual(native_landscape_dimensions(self.image,self.h)[:2],(2556,1178))
    def test_invalid_exif_missing_duplicate_bad_crc_not_accepted(self):
        self.window()
        for metadata in ([],[exif(1)],[exif(3)],[exif(5)],[exif(8,True)],[exif(8),exif(6)],[b"MM\0*\0\0\0\xff"]):
            self.image.write_bytes(png(1178,2556,metadata))
            with self.assertRaises(ValueError):native_landscape_dimensions(self.image,self.h)
        data=bytearray(png(1178,2556,[exif(8)]));n=data.index(b"eXIf");data[n+6]^=1
        self.image.write_bytes(data)
        with self.assertRaises(ValueError):inspect_png(self.image)
    def test_actual_window_wrong_orientation_scale_or_diagnostic_rejected(self):
        self.image.write_bytes(png(1178,2556,[exif(8)]))
        for w,h in ((393,852),(500,393),(852,600)):
            self.window(w,h)
            with self.assertRaises(ValueError):native_landscape_dimensions(self.image,self.h)
        self.window(extra="Window (Main), 0x56, {{0.0, 0.0}, {852, 393}}\n")
        with self.assertRaises(ValueError):native_landscape_dimensions(self.image,self.h)
        self.window(prefix="NO ACCEPTED CANONICAL RESULT\n")
        with self.assertRaises(ValueError):native_landscape_dimensions(self.image,self.h)
if __name__=="__main__":unittest.main()
