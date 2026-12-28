"""Build original 2560x1600 PSD with a real off-centre layer, using psd-tools."""
from psd_tools import PSDImage
from psd_tools.api.layers import PixelLayer,Group
from psd_tools.constants import Compression,Tag,BlendMode
from PIL import Image
from pathlib import Path
from io import BytesIO
doc=PSDImage.new("RGB",(2560,1600),color=(246,241,229))
g=Group.new(doc,name="Landscape ink");g.blend_mode=BlendMode.NORMAL;g.tagged_blocks.set_data(Tag.LAYER_ID,812)
im=Image.new("RGB",(19,13),(81,141,109))
PixelLayer.frompil(im,g,name="Far-edge registration",left=2470,top=1544,compression=Compression.ZIP_WITH_PREDICTION)
mem=BytesIO();doc.save(mem);mem.seek(0);low=PSDImage.open(mem).low_level
planes=low.image_data.get_data(low.header);low.image_data.compression=Compression.ZIP;low.image_data.set_data(planes,low.header)
file=Path(__file__).parent/'foreign-landscape.psd'
with file.open('wb') as out:low.write(out)
reopened=PSDImage.open(file);assert reopened.size==(2560,1600) and reopened[0][0].bbox==(2470,1544,2489,1557)
assert reopened.topil().getpixel((2472,1546))==(81,141,109)
print(file.name,file.stat().st_size)
