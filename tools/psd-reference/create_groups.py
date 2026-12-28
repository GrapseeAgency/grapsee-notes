"""Generate a small, independent Photoshop-format fixture using psd-tools, not Grapsee."""
from pathlib import Path
from PIL import Image
from psd_tools import PSDImage
from psd_tools.api.layers import Group, PixelLayer
from psd_tools.constants import BlendMode, Compression, Tag
import sys
doc=PSDImage.new("RGB",(64,64),color=(231,226,219))
def layer(parent,name,size,color,left=0,top=0):
    return PixelLayer.frompil(Image.new("RGBA",size,color),parent,name=name,left=left,top=top,compression=Compression.RLE)
def group(parent,name,lid,blend=BlendMode.NORMAL,visible=True,opacity=255,locked=False,opened=True):
    g=Group.new(parent,name=name,open_folder=opened);g.blend_mode=blend
    g.visible=visible;g.opacity=opacity;g.tagged_blocks.set_data(Tag.LAYER_ID,lid)
    if locked:g.lock()
    return g
layer(doc,"Paper",(64,64),(215,204,185,255))
a=group(doc,"Ink",310,BlendMode.MULTIPLY,True,173,True,False)
layer(a,"Ink under",(25,21),(230,93,75,241),4,6)
inner=group(a,"Line",311,BlendMode.SCREEN,False,140)
layer(inner,"Highlight",(11,9),(33,145,227,205),10,10)
layer(a,"Ink over",(8,7),(51,63,71,190),7,12)
group(doc,"Ink",312,BlendMode.NORMAL,True,255,False,True) # An empty same-name sibling.
b=group(doc,"Ink",313,BlendMode.NORMAL,True,200)
layer(b,"Top",(8,10),(74,130,97,255),40,38)
doc.save(sys.argv[1])
p=PSDImage.open(sys.argv[1])
def hierarchy(group):
    return [(x.name,x.layer_id,str(x.blend_mode),x.opacity,x.visible,hierarchy(x) if x.is_group() else None) for x in group]
print(hierarchy(p))
