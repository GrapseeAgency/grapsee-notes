"""Independent RGB8 native layer + merged-composite ZIP/prediction fixtures.
Python psd-tools 1.29.0 constructs all headers, compresses layer channels and
merged channel planes. No Grapsee encoder participates. No external artwork.
"""
from io import BytesIO
from pathlib import Path
from PIL import Image
from psd_tools import PSDImage
from psd_tools.api.layers import PixelLayer
from psd_tools.constants import Compression
root=Path(__file__).parent
def pixel(x,y):
    return ((37*x+23*y+171)%256,(11*x+71*y+3)%256,(211*x+19*y+93)%256)
im=Image.new("RGB",(64,64));im.putdata([pixel(x,y) for y in range(64) for x in range(64)])
for code in (Compression.ZIP,Compression.ZIP_WITH_PREDICTION):
    doc=PSDImage.new("RGB",(64,64),color=(0,0,0))
    PixelLayer.frompil(im,doc,name="ZIP gradient",compression=code)
    mem=BytesIO();doc.save(mem);mem.seek(0);low=PSDImage.open(mem).low_level
    # ZIP the merged image too: a *single* member across the channel planes.
    planes=low.image_data.get_data(low.header);low.image_data.compression=code;low.image_data.set_data(planes,low.header)
    file=root/f"foreign-zip-{int(code)}.psd"
    with file.open("wb") as out:low.write(out)
    reopened=PSDImage.open(file)
    assert reopened[0].topil().convert("RGB").tobytes()==im.tobytes() and reopened.topil().convert("RGB").tobytes()==im.tobytes()
    print(file.name,file.stat().st_size)
