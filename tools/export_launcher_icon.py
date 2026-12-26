#!/usr/bin/env python3
"""Render native launcher assets from the exact user-supplied vector.

The immutable source retains 6777 paths and 414 SVG gradients. Android's
adaptive mask supplies the final silhouette; the original ground and feather
are exported as separate layers without vector simplification or recoloring.
iOS requires an opaque raster AppIcon; its system applies the corner mask.
"""
from pathlib import Path
from tempfile import TemporaryDirectory
import copy,json,subprocess,xml.etree.ElementTree as ET
from PIL import Image

ROOT=Path(__file__).resolve().parents[1]
SOURCE=ROOT/'assets/icon/Grapsee-Notes-Gossamer-512.svg'
RES=ROOT/'android/app/src/main/res'
SVC=ROOT/'ios/App/NotesArt.xcassets/AppIcon.appiconset'
NS='http://www.w3.org/2000/svg'
ET.register_namespace('',NS)
def render(svg,out,size):
    subprocess.run(['inkscape',str(svg),'--export-type=png','--export-filename='+str(out),'--export-width='+str(size),'--export-height='+str(size)],check=True,stdout=subprocess.DEVNULL)
def store(image,path):
    path.parent.mkdir(parents=True,exist_ok=True);image.save(path,optimize=True)
def full_matte(image):
    matte=Image.new('RGBA',image.size,'#252529');matte.alpha_composite(image);return matte.convert('RGB')
def layer(original,which,destination):
    doc=copy.deepcopy(original)
    for node in list(doc):
        if node.tag.endswith('}g') and node.get('id')!=which:doc.remove(node)
    ET.ElementTree(doc).write(destination,encoding='utf-8',xml_declaration=True)
def main():
    src=ET.parse(SOURCE).getroot()
    assert src.attrib['viewBox']=='0 0 512 512'
    assert len(src.findall('.//{'+NS+'}path'))==6777
    assert len(src.findall('.//{'+NS+'}linearGradient'))==414
    with TemporaryDirectory() as tmp:
        temp=Path(tmp);original=temp/'original.png'
        render(SOURCE,original,1024)
        exact=Image.open(original).convert('RGBA')
        assert exact.size==(1024,1024)
        for density,size in [('mdpi',48),('hdpi',72),('xhdpi',96),('xxhdpi',144),('xxxhdpi',192)]:
            # Preserve the supplied rounded-square artwork on legacy devices.
            im=exact.resize((size,size),Image.Resampling.LANCZOS)
            for name in ('ic_launcher','ic_launcher_round'):store(im,RES/('mipmap-'+density)/(name+'.png'))
        # Android adaptive icon artboard = 108dp, its central viewport =72dp.
        # Register both original vector groups in that central viewport,
        # retaining original proportions and anchor. System-defined mask and
        # movement are not painted into the artwork.
        size=432;viewport=288;offset=(size-viewport)//2
        for name,id in [('ground','Ground-1'),('feather','Feather')]:
            layer(src,id,temp/(name+'.svg'))
            render(temp/(name+'.svg'),temp/(name+'.png'),576)
        ground=Image.open(temp/'ground.png').convert('RGBA').resize((viewport,viewport),Image.Resampling.LANCZOS)
        feather=Image.open(temp/'feather.png').convert('RGBA').resize((viewport,viewport),Image.Resampling.LANCZOS)
        bg=Image.new('RGBA',(size,size),'#252529');bg.alpha_composite(ground,(offset,offset))
        fg=Image.new('RGBA',(size,size),(0,0,0,0));fg.alpha_composite(feather,(offset,offset))
        # The feather fits the central 66dp safe zone (264×264 at 4x).
        box=fg.getchannel('A').getbbox();safe=(size-264)//2
        assert box and min(box[:2])>=safe-2 and max(box[2:])<=size-safe+2,box
        store(bg.convert('RGB'),RES/'drawable-nodpi/ic_launcher_background.png')
        store(fg,RES/'drawable-nodpi/ic_launcher_foreground.png')
        adaptive='''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
</adaptive-icon>
'''
        for name in ('ic_launcher','ic_launcher_round'):
            p=RES/'mipmap-anydpi-v26'/(name+'.xml');p.parent.mkdir(parents=True,exist_ok=True);p.write_text(adaptive)
        store(full_matte(exact),SVC/'AppIcon-1024.png')
        (SVC/'Contents.json').write_text(json.dumps({'images':[{'filename':'AppIcon-1024.png','idiom':'universal','platform':'ios','size':'1024x1024'}],'info':{'author':'xcode','version':1}},indent=2)+'\n')
        print('Exact original vector retained. Native legacy 48…192, adaptive layers 432, iOS opaque 1024. Feather safe-zone alpha bbox:',box)
if __name__=='__main__':main()
