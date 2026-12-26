"""Reconstruct text-free Note Editor artworks from the four authorized artboards.

Only the Note Editor's decorative regions/material edges are used. Checklist
remains native flat light/dark paper, with no image resources.
Usage: python tools/export_editor_art.py ../notes-editor-refs
"""
from pathlib import Path
import json,sys
import numpy as np
from PIL import Image,ImageDraw,ImageFilter

root=Path(__file__).resolve().parent.parent
refs=Path(sys.argv[1])
anddir=root/'android/app/src/main/res/drawable-nodpi'
iosdir=root/'ios/App/NotesArt.xcassets'

def write(name,img):
    p=anddir/(name+'.png');img.save(p,compress_level=3)
    d=iosdir/(name+'.imageset');d.mkdir(exist_ok=True)
    (d/(name+'.png')).write_bytes(p.read_bytes())
    (d/'Contents.json').write_text(json.dumps({'images':[{'filename':name+'.png','idiom':'universal'}],'info':{'author':'xcode','version':1}},indent=2)+'\n')
def smooth(v):
    v=np.clip(v,0,1);return v*v*(3-2*v)
def blend(bg,patch,x,y,top=0,bottom=0,left=0,right=0):
    a=np.asarray(patch.convert('RGBA')).copy();h,w=a.shape[:2]
    xx,yy=np.meshgrid(np.arange(w),np.arange(h))
    m=np.ones((h,w),np.float32)
    for coord,n in ((xx,left),(w-1-xx,right),(yy,top),(h-1-yy,bottom)):
        if n:m*=smooth(coord/n)
    a[:,:,3]=np.uint8(a[:,:,3]*m)
    z=Image.fromarray(a);bg.paste(z,(x,y),z)
def trim_leaf(image,dark):
    a=np.asarray(image.convert('RGB'),dtype=np.float32);r,g,b=a[:,:,0],a[:,:,1],a[:,:,2]
    # Gold/olive foliage is chromatically different from the ivory/green
    # wall. Mild dilation retains the petals and thin stem edge.
    if dark: m=smooth((g-b-4)/24)
    else: m=smooth((g-b-26)/31)
    mask=Image.fromarray(np.uint8(m*255)).filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.GaussianBlur(1.15))
    p=image.convert('RGBA');p.putalpha(mask);return p

def material(src,box,target,shape,keep=5,neutral=None):
    """Recover a pill's real metallic rim and material without any controls.
    Replace *all* interior pixels by an interpolation of plain material
    alongside the inner edge; no source label, divider or glyph is retained.
    """
    a=np.asarray(src.crop(box).convert('RGB'),dtype=np.float32)
    h,w=a.shape[:2];x,y=np.meshgrid(np.arange(w)+.5,np.arange(h)+.5)
    rad=min(h/2,w/2) if shape=='pill' else min(h,w)*.47
    # Signed distance from centered rounded rectangle / capsule boundary.
    qx=np.abs(x-w/2)-(w/2-rad);qy=np.abs(y-h/2)-(h/2-rad)
    sd=np.sqrt(np.maximum(qx,0)**2+np.maximum(qy,0)**2)+np.minimum(np.maximum(qx,qy),0)-rad
    inside=-sd
    out=np.empty_like(a)
    for row in range(h):
        # Adjacent plain material lies on both inner side edges, before
        # the centered button labels. Fall back to nearest clean row if
        # the curved cap lacks a wide interior.
        inds=np.where(inside[row]>=max(keep+1,8))[0]
        if len(inds)>12:
            li=inds[:min(7,len(inds)//3)];ri=inds[-min(7,len(inds)//3):]
            l=np.median(a[row,li],axis=0);r=np.median(a[row,ri],axis=0)
        elif row: l=out[row-1,0];r=out[row-1,-1]
        else: l=a[h//2,min(w//4,14)];r=a[h//2,w-min(w//4,14)-1]
        frac=np.linspace(0,1,w,dtype=np.float32)[:,None]
        out[row]=l*(1-frac)+r*frac
    # The outside rim itself is exact source metal; every part of the face
    # beyond narrow rim depth is synthesized from plain material.
    if neutral is not None:
        # Footer includes several nested chips nearly touching its side
        # edges. Sample the already-clean tool-bar material instead of
        # allowing the selected Save chip's gold glow to contaminate it.
        ref=np.asarray(neutral.convert('RGB'),dtype=np.float32)
        rh,rw=ref.shape[:2]
        for row in range(h):
            r0=min(rh-1,int(row*rh/h))
            color=np.median(ref[r0,rw//3:2*rw//3],axis=0)
            out[row]=color
    preserve=1-smooth((inside-keep)/3)
    rgb=a*preserve[:,:,None]+out*(1-preserve[:,:,None])
    alpha=smooth((inside+.6)/1.2)
    tile=Image.fromarray(np.uint8(np.dstack((rgb,alpha*255))))
    return tile.resize(target,Image.Resampling.LANCZOS)

for theme,n in [('light',30309),('dark',30310)]:
    src=Image.open(refs/(str(n)+'.png')).convert('RGB')
    assert src.size==(934,1684)
    dark=theme=='dark'
    # Preserve actual paper/green material without any body placeholder.
    blank=src.crop((0,575,934,1018))
    bg=blank.resize((934,1684),Image.Resampling.LANCZOS)
    # The original upper areas are cut only where they contain real foliage.
    left=trim_leaf(src.crop((0,0,33,184)),dark);blend(bg,left,0,0,bottom=18,right=10)
    topbox=(400,0,627,77) if dark else (407,0,568,67)
    top=trim_leaf(src.crop(topbox),dark);blend(bg,top,topbox[0],0,left=12,right=12,bottom=16)
    rightbox=(686,168,934,348) if dark else (705,172,934,346)
    right=trim_leaf(src.crop(rightbox),dark);blend(bg,right,rightbox[0],rightbox[1],top=12,bottom=15,left=19)
    # Blank native lower panel. The actual OS gesture and control bars are
    # excluded; clear bottom-strip samples provide the same native material.
    lower=src.crop((0,1620,934,1643)).resize((934,350),Image.Resampling.LANCZOS)
    blend(bg,lower,0,1334,top=20)
    # Exact text-free real editor scenic band: books/cup or lantern, pen and
    # table. The entire tool bar begins below the crop. No scene is stretched.
    y=1028 if dark else 1091
    scene=src.crop((0,y,934,1341))
    blend(bg,scene,0,y,top=56)
    # Preserve organic foliage tips during the gentle sky/paper transition.
    foliage=trim_leaf(scene.crop((0,0,934,56)),dark)
    blend(bg,foliage,0,y,bottom=10)
    write(theme+'_editor_scene',bg)
    # Gold leaf centered on the editor divider, no neighboring horizontal line.
    leaf=trim_leaf(src.crop((451,342,491,380)),dark)
    write(theme+'_editor_leaf_divider',leaf)
    # Exact material/rim source crops with all native controls removed.
    atlas=Image.new('RGBA',(930,540),(0,0,0,0))
    boxes=(
        [(35,391,899,480),(28,1344,907,1471),(39,1495,899,1616),
         (326,1508,611,1602),(631,1507,890,1603),(62,1509,146,1601)]
        if not dark else
        [(34,390,899,481),(24,1342,909,1475),(38,1496,896,1616),
         (319,1510,606,1601),(629,1508,893,1604),(57,1510,143,1599)])
    tiles=[((0,0),(880,94),'pill',5),((0,110),(892,130),'pill',6),
           ((0,256),(872,122),'pill',5),((0,394),(280,90),'pill',5),
           ((300,394),(265,94),'pill',8),((580,394),(84,84),'circle',5)]
    neutral=None
    for i,(box,(pos,dim,shape,keep)) in enumerate(zip(boxes,tiles)):
        z=material(src,box,dim,shape,keep,neutral=neutral if i==2 else None)
        if i==1: neutral=z
        atlas.paste(z,pos)
    write(theme+'_editor_chrome',atlas)
