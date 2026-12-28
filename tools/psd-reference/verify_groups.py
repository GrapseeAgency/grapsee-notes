"""Independently compare real PSD section structure, locks, per-layer pixels and merged pixels.
Usage: python verify_groups.py foreign-isolated-groups.psd grapsee-reexport.psd
Requires psd-tools 1.29.0 (not used by the app).
"""
from sys import argv
from hashlib import sha256
from psd_tools import PSDImage
from psd_tools.constants import Tag
def raw_image(image):
    if image is None:return None
    image=image.convert('RGBA')
    return image.size,sha256(image.tobytes()).hexdigest()
def semantic_records(parent):
    rows=[]
    for x in parent:
        if x.is_group():
            info=x.tagged_blocks.get_data(Tag.SECTION_DIVIDER_SETTING)
            locks=x.tagged_blocks.get_data(Tag.PROTECTED_SETTING)
            value=getattr(locks,"value",locks) or 0
            rows.append(("group",x.name,x.layer_id,x.blend_mode.value,x.visible,x.opacity,bool(int(value)&0x80000000 or int(value)==7),int(info.kind),semantic_records(x)))
        else:
            rows.append(("pixel",x.name,x.blend_mode.value,x.visible,x.opacity,x.bbox,raw_image(x.topil()),raw_image(x.mask.topil()) if x.mask else None))
    return rows
ref,actual=(PSDImage.open(f) for f in argv[1:])
assert ref.size==actual.size and semantic_records(ref)==semantic_records(actual),"Layer/group/paint/pixel difference"
assert raw_image(ref.topil())==raw_image(actual.topil()),"Merged image difference"
# A matching embedded preview alone is not sufficient. Ignore it and render
# each file from its actual nested pixel, mask, blend and opacity records.
assert raw_image(ref.composite(force=True,ignore_preview=True))==raw_image(actual.composite(force=True,ignore_preview=True)),"Independently composited artwork differs"
def count(parent):
    groups=leaves=0
    for layer in parent:
        if layer.is_group():
            a,b=count(layer);groups+=1+a;leaves+=b
        else:leaves+=1
    return groups,leaves
groups,leaves=count(actual)
print(f"psd-tools: {groups} numeric folder identities, {leaves} pixel layers, stack order, paint, masks, embedded composite and freshly composited {actual.width}×{actual.height} RGBA: all equal.")
