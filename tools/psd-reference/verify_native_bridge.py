"""Compare an actual app PNG + re-exported PSD with an independent PSD (psd-tools 1.29).
Usage: python verify_native_bridge.py source.psd saved.psd live.png
A fully transparent pixel has no visual RGB. For the premultiplied Android/iOS
native raster, compare alpha exactly and associated display RGB to 2/255.
For the actual serialized editable layer tree, ignore neither paint nor masks.
"""
import json,sys
from psd_tools import PSDImage
from psd_tools.constants import Tag
from PIL import Image
import numpy as np

def paint(im):
    if im is None:return None
    a=np.asarray(im.convert("RGBA"),dtype=np.uint16).copy()
    a[:,:,:3]=(a[:,:,:3]*a[:,:,3:4]+127)//255
    return a.view(np.int16)  # all stored components are now 0..255
def rows(group):
    results=[]
    for x in group:
        if x.is_group():
            lock=x.tagged_blocks.get_data(Tag.PROTECTED_SETTING)
            flags=int(getattr(lock,"value",lock) or 0)
            results.append(("folder",x.layer_id,x.name,x.blend_mode.value,x.opacity,x.visible,
                        bool(flags & 0x80000000 or flags == 7),int(x.tagged_blocks.get_data(Tag.SECTION_DIVIDER_SETTING).kind),rows(x)))
        else:
            # Rows can carry premultiplied PNGs through a native editor. Compare
            # layer paint and masks separately from recomposition (which can hide them).
            mask=x.mask
            results.append(("layer",x.name,x.blend_mode.value,x.opacity,x.visible,x.bbox,x.clipping,
                            paint(x.topil()).tobytes() if x.topil() else None,
                            (mask.bbox,mask.background_color,mask.disabled,mask.topil().convert("L").tobytes()) if mask is not None else None))
    return results
def compare(ref,got):
    d=np.abs(ref-got)
    return {"maxAlphaDelta":int(d[:,:,3].max()),"maxAssociatedRgbDelta":int(d[:,:,:3].max()),
            "differentVisiblePixels":int(np.any(d!=0,axis=2).sum()),"size":[ref.shape[1],ref.shape[0]]}

if __name__=="__main__":
    ref,actual=map(PSDImage.open,sys.argv[1:3])
    with Image.open(sys.argv[3]) as live:
        assert ref.size==actual.size==live.size
        original=paint(ref.composite(force=True,ignore_preview=True))
        rebuilt=paint(actual.composite(force=True,ignore_preview=True))
        summary={"treePixelMasksPaintAndDisclosureExact":rows(ref)==rows(actual),
                 "forcedIndependentLayerRecomposition":compare(original,rebuilt),
                 "nativeLiveVsIndependent":compare(original,paint(live)),
                 "nativeEmbeddedVsLive":compare(paint(actual.topil()),paint(live))}
    print(json.dumps(summary,sort_keys=True))
    assert summary["treePixelMasksPaintAndDisclosureExact"],"PSD layer topology, masks or paint drifted"
    assert summary["forcedIndependentLayerRecomposition"]["differentVisiblePixels"]==0
    assert summary["nativeLiveVsIndependent"]["maxAlphaDelta"]==0
    assert summary["nativeLiveVsIndependent"]["maxAssociatedRgbDelta"]<=2
    assert summary["nativeEmbeddedVsLive"]["differentVisiblePixels"]==0
